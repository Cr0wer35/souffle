//! Tells the admins by e-mail that something stopped for everyone, that payments were not read, or that someone wrote: at most one message a day for
//! each reason.

use std::sync::Arc;

use sqlx::PgPool;

use crate::email::alert::alert_email;
use crate::email::{MailError, Mailer};
use crate::usage::budget::Budget;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Alert {
    /// The accounts that share it have used the day's budget (`usage::budget`).
    BudgetReached(Budget),
    /// Every sign-in e-mail of the day has been sent.
    NoMailLeft,
    /// The first feedback of the day. What it says stays in the database.
    FeedbackArrived,
    /// Customers of Stripe whose nightly reading failed (`billing::sync`).
    PaymentsNotRead,
}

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
            Self::FeedbackArrived => "Souffle\u{a0}: un avis vous attend",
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
                "Quelqu’un vient d’écrire depuis Souffle. Pour le lire\u{a0}: le back-office, page «\u{a0}Retours\u{a0}». D’autres \
                 avis peuvent suivre aujourd’hui\u{a0}: un seul e-mail part par jour."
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
        }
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
        let first_today = sqlx::query!(
            "INSERT INTO alerts (day, kind) VALUES ((now() AT TIME ZONE 'Europe/Paris')::date, $1) ON CONFLICT DO NOTHING",
            alert.kind()
        )
        .execute(&self.pool)
        .await?
        .rows_affected()
            == 1;
        if !first_today {
            return Ok(());
        }
        match alert {
            Alert::FeedbackArrived => tracing::info!("feedback arrived"),
            Alert::PaymentsNotRead => tracing::error!("payments not read again"),
            _ => tracing::error!(alert = alert.kind(), "limit reached for everyone"),
        }
        self.send_to_all(alert).await
    }

    /// Enough when one admin got it; when none did, the next refusal tries again.
    async fn send_to_all(&self, alert: Alert) -> Result<(), AlertError> {
        let mut failure = None;
        let mut delivered = 0;
        for to in self.to.iter() {
            let email = alert_email(to, alert.subject(), alert.text());
            match self.mailer.send(&email).await {
                Ok(()) => delivered += 1,
                Err(error) => failure = Some(error),
            }
        }
        let Some(failure) = failure.filter(|_| delivered == 0) else {
            return Ok(());
        };
        self.let_the_next_one_try(alert).await?;
        Err(failure.into())
    }

    async fn let_the_next_one_try(&self, alert: Alert) -> Result<(), sqlx::Error> {
        sqlx::query!(
            "DELETE FROM alerts WHERE day = (now() AT TIME ZONE 'Europe/Paris')::date AND kind = $1",
            alert.kind()
        )
        .execute(&self.pool)
        .await?;
        Ok(())
    }
}
