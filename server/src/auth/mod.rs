//! Accounts and sign-in by e-mail link: single-use tokens, opaque sessions, limits.
//! Depends on `db` and on `email` through the `Mailer` trait; never on `http`.

pub mod account;
pub mod error;
pub mod magic_link;
pub mod open_page;
pub mod rate_limit;
pub mod routes;
pub mod secret;
pub mod session;

#[cfg(test)]
mod tests;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;

use crate::email::Mailer;
use crate::usage::quota::Limits;
use rate_limit::SignInLimits;

#[derive(Clone)]
pub struct AuthState {
    pub pool: PgPool,
    pub mailer: Arc<dyn Mailer>,
    /// Base of the link written in the e-mail, without a trailing slash.
    pub public_url: Arc<str>,
    pub limits: Arc<SignInLimits>,
    /// Shown by `GET /v1/me`.
    pub quotas: Arc<Limits>,
}

impl FromRef<AuthState> for PgPool {
    fn from_ref(state: &AuthState) -> Self {
        state.pool.clone()
    }
}
