//! Tells the admins by e-mail that something stopped for everyone or that payments were not read, at most once a day for
//! each reason; that someone wrote, each time, up to `FEEDBACK_MAILS_PER_DAY`; and that a refund owed did not leave, once
//! a day for each payment or withdrawal.

use std::sync::Arc;

use sqlx::PgPool;

use crate::email::alert::alert_email;
use crate::email::{MailError, Mailer};
use crate::rate_limit::RateLimiter;
use crate::usage::budget::Budget;

const SUBJECT_REFUND_OWED: &str = "Souffle\u{a0}: un remboursement demandé n’est pas parti";

/// One e-mail for each feedback, up to this many a day: Brevo's 300 are shared with the sign-in e-mails.
pub const FEEDBACK_MAILS_PER_DAY: u32 = 20;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Alert {
    /// The accounts that share it have used the day's budget (`usage::budget`).
    BudgetReached(Budget),
    /// Every sign-in e-mail of the day has been sent.
    NoMailLeft,
    /// Each feedback, up to `FEEDBACK_MAILS_PER_DAY`. What it says stays in the database.
    FeedbackArrived,
    /// Customers of Stripe whose nightly reading failed (`billing::sync`).
    PaymentsNotRead,
}

/// Somebody changed their mind in time and the money did not leave (`billing::refund`, `billing::withdrawal`).
const REFUND_OWED: &str = "refund_owed";

impl Alert {
    fn kind(self) -> &'static str {
        match self {
            Self::BudgetReached(Budget::Trials) => "trials_budget_reached",
            Self::BudgetReached(Budget::Testers) => "testers_budget_reached",
            Self::BudgetReached(Budget::Free) => "free_budget_reached",
            Self::NoMailLeft => "no_mail_left",
            Self::FeedbackArrived => "feedback_arrived",
            Self::PaymentsNotRead => "payments_not_read",
        }
    }

    fn subject(self) -> &'static str {
        match self {
            Self::BudgetReached(Budget::Trials) => "Souffle\u{a0}: budget des essais atteint aujourd’hui",
            Self::BudgetReached(Budget::Testers) => "Souffle\u{a0}: budget des testeurs atteint aujourd’hui",
            Self::BudgetReached(Budget::Free) => "Souffle\u{a0}: budget de la part gratuite atteint aujourd’hui",
            Self::NoMailLeft => "Souffle\u{a0}: plus d’e-mail de connexion aujourd’hui",
            Self::FeedbackArrived => "Souffle\u{a0}: un nouvel avis",
            Self::PaymentsNotRead => "Souffle\u{a0}: des paiements n’ont pas été relus",
        }
    }

    fn text(self) -> &'static str {
        match self {
            Self::BudgetReached(Budget::Trials) => {
                "Les comptes en essai ont consommé leur budget du jour. Ils sont refusés jusqu’à minuit, heure de Paris\u{a0}; \
                 les autres ne sont pas touchés. Les comptes les plus chers\u{a0}: «\u{a0}support.sh costs\u{a0}» sur le VPS. \
                 Le budget\u{a0}: SOUFFLE_TRIALS_DAILY_BUDGET_DOLLARS."
            }
            Self::BudgetReached(Budget::Testers) => {
                "Les comptes offerts ont consommé leur budget du jour. Ils sont refusés jusqu’à minuit, heure de Paris. Les \
                 comptes les plus chers\u{a0}: «\u{a0}support.sh costs\u{a0}» sur le VPS. Le budget\u{a0}: \
                 SOUFFLE_TESTERS_DAILY_BUDGET_DOLLARS."
            }
            Self::BudgetReached(Budget::Free) => {
                "Les comptes restés en gratuit après leur essai ont consommé leur budget du jour. Ils sont refusés jusqu’à \
                 minuit, heure de Paris\u{a0}; les autres ne sont pas touchés. Les comptes les plus chers\u{a0}: «\u{a0}support.sh \
                 costs\u{a0}» sur le VPS. Le budget\u{a0}: SOUFFLE_FREE_DAILY_BUDGET_DOLLARS."
            }
            Self::NoMailLeft => {
                "Tous les e-mails de connexion prévus pour 24 heures sont partis. Plus personne ne peut se connecter à un \
                 nouveau Mac en attendant\u{a0}; les sessions ouvertes continuent. La limite\u{a0}: SOUFFLE_MAILS_PER_DAY, à garder \
                 sous celle de Brevo."
            }
            Self::FeedbackArrived => {
                "Quelqu’un vient d’écrire depuis Souffle. Pour le lire et lui répondre\u{a0}: le back-office, page «\u{a0}Retours\u{a0}». \
                 Au-delà de 20\u{a0}avis dans la journée, plus aucun e-mail ne part avant demain\u{a0}; les avis, eux, arrivent tous."
            }
            Self::PaymentsNotRead => {
                "La relecture de la nuit chez Stripe a échoué pour au moins un client\u{a0}: son accès peut s’arrêter alors qu’il \
                 paie. Lesquels\u{a0}: «\u{a0}customer not read again\u{a0}» dans les journaux de l’api. Redémarrer l’api relit \
                 tout le monde."
            }
        }
    }
}

#[derive(Clone)]
pub struct Alerts {
    pool: PgPool,
    mailer: Arc<dyn Mailer>,
    to: Arc<[String]>,
    feedback_mails: Arc<RateLimiter<()>>,
}

#[derive(Debug, thiserror::Error)]
enum AlertError {
    #[error("{0}")]
    Mail(#[from] MailError),
    #[error("{0}")]
    Database(#[from] sqlx::Error),
}

impl Alerts {
    pub fn new(pool: PgPool, mailer: Arc<dyn Mailer>, to: Vec<String>) -> Self {
        Self {
            pool,
            mailer,
            to: to.into(),
            feedback_mails: Arc::new(RateLimiter::per_day(FEEDBACK_MAILS_PER_DAY)),
        }
    }

    /// One e-mail for each feedback, up to the day's number. Returns at once.
    pub fn feedback_arrived(&self) {
        if !self.feedback_mails.allow(()) {
            return;
        }
        let alerts = self.clone();
        tokio::spawn(async move {
            tracing::info!("feedback arrived");
            if let Err(error) = alerts.send_to_all(Alert::FeedbackArrived).await {
                tracing::error!(alert = Alert::FeedbackArrived.kind(), error = %error, "alert not sent");
            }
        });
    }

    /// Once a day for each payment (`pi_…`) or withdrawal (its id) whose money is owed and did not leave. Returns at once.
    pub fn refund_owed(&self, about: &str) {
        let alerts = self.clone();
        let about = about.to_owned();
        tokio::spawn(async move {
            if let Err(error) = alerts.tell_refund_owed(&about).await {
                tracing::error!(alert = REFUND_OWED, error = %error, "alert not sent");
            }
        });
    }

    async fn tell_refund_owed(&self, about: &str) -> Result<(), AlertError> {
        let kind = format!("{REFUND_OWED}:{about}");
        if !self.first_today(&kind).await? {
            return Ok(());
        }
        tracing::error!(about, "a refund is owed and did not leave");
        let text = format!(
            "Quelqu’un a renoncé à son achat dans les 14\u{a0}jours et l’argent n’est pas parti, ou est revenu\u{a0}: \
             {about}. La demande reste ouverte\u{a0}: Souffle la reprend chaque nuit et une fois de plus quand un remboursement \
             échoue, puis vous prévient chaque jour tant qu’elle n’est pas réglée. La loi donne 14\u{a0}jours à partir de la \
             demande pour rembourser. Pour la régler à la main\u{a0}: un remboursement de ce paiement dans le tableau de bord de \
             Stripe, que Souffle reconnaît la nuit suivante\u{a0}; si la carte est fermée, un autre moyen, et l’adresse du client \
             est chez Stripe."
        );
        self.deliver(&kind, SUBJECT_REFUND_OWED, &text).await
    }

    /// Returns at once: the request that found the limit does not wait for the e-mail.
    pub fn raise(&self, alert: Alert) {
        let alerts = self.clone();
        tokio::spawn(async move {
            if let Err(error) = alerts.send_once_a_day(alert).await {
                tracing::error!(alert = alert.kind(), error = %error, "alert not sent");
            }
        });
    }

    async fn send_once_a_day(&self, alert: Alert) -> Result<(), AlertError> {
        if !self.first_today(alert.kind()).await? {
            return Ok(());
        }
        match alert {
            Alert::PaymentsNotRead => tracing::error!("payments not read again"),
            _ => tracing::error!(alert = alert.kind(), "limit reached for everyone"),
        }
        self.send_to_all(alert).await
    }

    async fn send_to_all(&self, alert: Alert) -> Result<(), AlertError> {
        self.deliver(alert.kind(), alert.subject(), alert.text()).await
    }

    /// Enough when one admin got it; when none did, the next one of that kind tries again.
    async fn deliver(&self, kind: &str, subject: &str, text: &str) -> Result<(), AlertError> {
        let mut failure = None;
        let mut delivered = 0;
        for to in self.to.iter() {
            match self.mailer.send(&alert_email(to, subject, text)).await {
                Ok(()) => delivered += 1,
                Err(error) => failure = Some(error),
            }
        }
        let Some(failure) = failure.filter(|_| delivered == 0) else {
            return Ok(());
        };
        self.forget_today(kind).await?;
        Err(failure.into())
    }

    async fn first_today(&self, kind: &str) -> Result<bool, sqlx::Error> {
        let written = sqlx::query!(
            "INSERT INTO alerts (day, kind) VALUES ((now() AT TIME ZONE 'Europe/Paris')::date, $1) ON CONFLICT DO NOTHING",
            kind
        )
        .execute(&self.pool)
        .await?;
        Ok(written.rows_affected() == 1)
    }

    /// None of us got it: the next one tries again.
    async fn forget_today(&self, kind: &str) -> Result<(), sqlx::Error> {
        sqlx::query!(
            "DELETE FROM alerts WHERE day = (now() AT TIME ZONE 'Europe/Paris')::date AND kind = $1",
            kind
        )
        .execute(&self.pool)
        .await?;
        Ok(())
    }
}
