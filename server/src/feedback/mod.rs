//! What people write to us from the app (« Votre avis »). Depends on `auth` (who writes) and `alert` (telling us).

pub mod record;
pub mod routes;

use axum::extract::FromRef;
use sqlx::PgPool;

use crate::alert::Alerts;

#[derive(Clone)]
pub struct FeedbackState {
    pub pool: PgPool,
    pub alerts: Alerts,
}

impl FromRef<FeedbackState> for PgPool {
    fn from_ref(state: &FeedbackState) -> Self {
        state.pool.clone()
    }
}
