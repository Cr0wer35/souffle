//! Accounts and sign-in by e-mail link: single-use tokens, opaque sessions, limits.
//! Depends on `db`, on `usage` for what an account may use, and on `email` through the `Mailer` trait; never on `http`.

pub mod account;
pub mod address;
pub mod error;
pub mod limits;
pub mod magic_link;
pub mod open_page;
pub mod routes;
pub mod secret;
pub mod session;
pub mod site_form;
pub mod source;
pub mod trial_history;

#[cfg(test)]
mod tests;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;

use crate::alert::Alerts;
use crate::email::Mailer;
use crate::usage::access::Allowances;
use limits::SignInLimits;
use trial_history::HistoryKey;

#[derive(Clone)]
pub struct AuthState {
    pub pool: PgPool,
    pub mailer: Arc<dyn Mailer>,
    pub alerts: Alerts,
    /// Base of the link written in the e-mail, without a trailing slash.
    pub public_url: Arc<str>,
    pub limits: Arc<SignInLimits>,
    pub history_key: HistoryKey,
    /// Shown by `GET /v1/me`.
    pub allowances: Arc<Allowances>,
}

impl FromRef<AuthState> for PgPool {
    fn from_ref(state: &AuthState) -> Self {
        state.pool.clone()
    }
}
