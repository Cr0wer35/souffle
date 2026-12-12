//! Numbers for us: aggregates over accounts and usage, for a signed-in admin. Read-only, never an e-mail out.
//! Depends on `auth` (session, account) and `usage` (prices); nothing depends on it.

pub mod access;
pub mod error;
pub mod routes;
pub mod stats;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;

use access::Admins;

#[derive(Clone)]
pub struct AdminState {
    pub pool: PgPool,
    pub admins: Arc<Admins>,
    /// Euros for one dollar, for the estimated cost (`SOUFFLE_EUR_PER_USD`).
    pub eur_per_usd: f64,
}

impl FromRef<AdminState> for PgPool {
    fn from_ref(state: &AdminState) -> Self {
        state.pool.clone()
    }
}
