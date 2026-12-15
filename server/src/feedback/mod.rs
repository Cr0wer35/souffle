//! What people write to us from the app (« Votre avis »), with an account or without. Depends on `auth` (who writes)
//! and `alert` (telling us).

pub mod record;
pub mod routes;

use std::net::IpAddr;
use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;

use crate::alert::Alerts;
use crate::rate_limit::RateLimiter;

#[derive(Clone)]
pub struct FeedbackState {
    pub pool: PgPool,
    pub alerts: Alerts,
    /// Without an account: `record::ANONYMOUS_PER_HOUR` per network.
    pub anonymous: Arc<RateLimiter<IpAddr>>,
}

impl FromRef<FeedbackState> for PgPool {
    fn from_ref(state: &FeedbackState) -> Self {
        state.pool.clone()
    }
}
