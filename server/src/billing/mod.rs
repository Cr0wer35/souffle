//! Paying: a subscription or the lifetime offer, through Stripe's own pages. No card number comes here.
//!
//! Access comes from what Stripe says when asked (`sync`), never from the app, from the page people come back to, nor
//! from what a webhook carries. Test mode only: the server does not start with a live key (`stripe::SecretKey`).

mod acknowledgement;
pub mod checkout;
pub mod customer;
mod deadline;
mod departure;
pub mod error;
pub mod leaving;
mod leaving_link;
mod leaving_page;
pub mod leaving_site;
mod night;
pub mod offer;
mod owed;
pub mod paid;
pub mod reason;
mod refund;
mod renewal;
mod request;
pub mod return_page;
pub mod routes;
mod shown;
pub mod signature;
mod staying;
mod stopping;
pub mod stripe;
pub mod sync;
pub mod turns;
pub mod webhook;
pub mod withdrawal;

pub use night::every_night;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;
use uuid::Uuid;

use crate::alert::Alerts;
use crate::auth::limits::SignInLimits;
use crate::auth::site_form::FormLimits;
use crate::auth::trial_history::HistoryKey;
use crate::email::Mailer;
use crate::rate_limit::RateLimiter;
use signature::WebhookSecret;
use stripe::{SecretKey, Stripe};
use turns::Turns;

/// Payment pages and portals together, for one account: each one is several calls to Stripe.
pub const PAGES_PER_HOUR: u32 = 20;

/// An e-mail the law wants, taken by a task this long ago and not sent: the task is gone with the api.
const LAW_MAIL_TAKEN_FOR: &str = "10 minutes";

#[derive(Clone)]
pub struct BillingState {
    pub pool: PgPool,
    pub stripe: Arc<Stripe>,
    /// Without it, no event is believed.
    pub webhook_secret: Option<WebhookSecret>,
    /// For the nightly reading.
    pub alerts: Alerts,
    /// Where Stripe sends people back.
    pub public_url: Arc<str>,
    /// The public site, without a trailing slash.
    pub site_url: Arc<str>,
    pub mailer: Arc<dyn Mailer>,
    /// The e-mails of the day, shared with sign-in.
    pub limits: Arc<SignInLimits>,
    /// For `leaving`.
    pub history_key: HistoryKey,
    /// `PAGES_PER_HOUR` for each account.
    pub pages: Arc<RateLimiter<Uuid>>,
    /// The site's form to leave without the app.
    pub leaving_form: FormLimits,
    /// Paying and leaving, one at a time for an account.
    pub turns: Arc<Turns>,
}

/// Both or none: a key alone would take money and never hear about it. And never without an admin to alert: what a
/// refund or a dispute waits for would be told to nobody. `Err` says what to change.
pub fn secrets(
    api_key: Option<String>,
    webhook_secret: Option<String>,
    admin_emails: &[String],
) -> Result<Option<(SecretKey, WebhookSecret)>, &'static str> {
    match (api_key, webhook_secret) {
        (None, None) => Ok(None),
        (Some(_), Some(_)) if admin_emails.is_empty() => {
            Err("SOUFFLE_ADMIN_EMAILS is empty: with payments open, the alerts about money owed would reach nobody")
        }
        (Some(api_key), Some(webhook_secret)) => {
            let api_key =
                SecretKey::for_tests(api_key).ok_or("STRIPE_API_KEY: only a test key (sk_test_, rk_test_)")?;
            Ok(Some((api_key, WebhookSecret::new(&webhook_secret))))
        }
        _ => Err("STRIPE_API_KEY and STRIPE_WEBHOOK_SECRET go together: set both or none"),
    }
}

impl FromRef<BillingState> for PgPool {
    fn from_ref(state: &BillingState) -> Self {
        state.pool.clone()
    }
}

#[cfg(test)]
mod tests {
    use super::secrets;

    #[test]
    fn a_key_without_its_webhook_secret_does_not_start() {
        let given = |key: &str, secret: &str| {
            secrets(some(key), some(secret), &["claire@example.fr".to_owned()]).map(|both| both.is_some())
        };
        assert_eq!(given("", ""), Ok(false));
        assert_eq!(given("sk_test_1", "whsec_1"), Ok(true));
        assert!(given("sk_test_1", "").is_err());
        assert!(given("", "whsec_1").is_err());
        assert!(given("sk_live_1", "whsec_1").is_err());
    }

    /// Money owed back, a dispute, an e-mail the law wants: each alert would reach nobody.
    #[test]
    fn payments_without_an_admin_to_alert_do_not_start() {
        let given = |key: &str, secret: &str| secrets(some(key), some(secret), &[]).map(|both| both.is_some());
        assert!(given("sk_test_1", "whsec_1").is_err_and(|error| error.contains("SOUFFLE_ADMIN_EMAILS")));
        assert_eq!(
            given("", ""),
            Ok(false),
            "without payments, nobody to alert is no reason to stop"
        );
    }

    fn some(value: &str) -> Option<String> {
        (!value.is_empty()).then(|| value.to_owned())
    }
}
