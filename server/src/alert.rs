//! Tells the admins by e-mail that something stopped for everyone: at most one message a day for each reason.

use std::sync::Arc;

use sqlx::PgPool;

use crate::email::alert::alert_email;
use crate::email::{MailError, Mailer};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Alert {
    /// The accounts that do not pay have used the day's budget (`usage::budget`).
    FreeBudgetReached,
    /// Every sign-in e-mail of the day has been sent.
    NoMailLeft,
}

impl Alert {
    fn kind(self) -> &'static str {
        match self {
            Self::FreeBudgetReached => "free_budget_reached",
            Self::NoMailLeft => "no_mail_left",
        }
    }

    fn subject(self) -> &'static str {
        match self {
            Self::FreeBudgetReached => "Souffle\u{a0}: budget gratuit du jour atteint",
            Self::NoMailLeft => "Souffle\u{a0}: plus d’e-mail de connexion aujourd’hui",
        }
    }

    fn text(self) -> &'static str {
        match self {
            Self::FreeBudgetReached => {
                "Les comptes qui ne paient pas ont consommé le budget du jour. Ils sont refusés jusqu’à minuit, heure de \
                 Paris. Les comptes les plus chers\u{a0}: «\u{a0}support.sh costs\u{a0}» sur le VPS. Le budget\u{a0}: \
                 SOUFFLE_UNPAID_DAILY_BUDGET_DOLLARS."
            }
            Self::NoMailLeft => {
                "Tous les e-mails de connexion prévus pour 24 heures sont partis. Plus personne ne peut se connecter à un \
                 nouveau Mac en attendant\u{a0}; les sessions ouvertes continuent. La limite\u{a0}: SOUFFLE_MAILS_PER_DAY, à garder \
                 sous celle de Brevo."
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
        tracing::error!(alert = alert.kind(), "limit reached for everyone");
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
