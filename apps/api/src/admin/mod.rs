//! The back office: what people wrote and aggregates over accounts and usage, for the admins. It changes no account by
//! itself: it settles a feedback, answers it by e-mail, and makes invitations, which `auth::invitation` applies. Depends on
//! `auth`, `usage` and `email`; nothing depends on it.

pub mod access;
pub mod error;
mod feedback;
mod income;
mod invitations;
mod newcomers;
mod people;
mod performance;
pub mod reply;
pub mod routes;
mod sign_in;
pub mod stats;
pub mod web_session;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;

use crate::auth::limits::SignInLimits;
use crate::email::Mailer;
use crate::usage::access::Allowances;
use access::Admins;

#[derive(Clone)]
pub struct AdminState {
    pub pool: PgPool,
    pub admins: Arc<Admins>,
    /// Where the back office is, the only origin a write may come from. `None`: nobody signs in.
    pub url: Option<Arc<str>>,
    pub mailer: Arc<dyn Mailer>,
    /// Where people's answers to our replies go (`SOUFFLE_REPLY_TO`); None: to the sender.
    pub reply_to: Option<Arc<str>>,
    /// Those of the app: one address or one network counts once, wherever it asks.
    pub limits: Arc<SignInLimits>,
    pub allowances: Arc<Allowances>,
    /// Euros for one dollar, for the estimated cost (`SOUFFLE_EUR_PER_USD`).
    pub eur_per_usd: f64,
    /// The public site, where an invitation's link leads, without a trailing slash.
    pub site_url: Arc<str>,
}

impl FromRef<AdminState> for PgPool {
    fn from_ref(state: &AdminState) -> Self {
        state.pool.clone()
    }
}
