//! The progress of the Mac's game, one total per account: numbers, days, badges and hashes of apps, never a text.
//! Depends on `auth` (who is signed in); `auth`, `usage` and `billing` do not know it.

pub mod record;
pub mod routes;
pub mod shape;

use axum::extract::FromRef;
use axum::extract::rejection::JsonRejection;
use sqlx::PgPool;

#[derive(Clone)]
pub struct ProgressState {
    pub pool: PgPool,
}

impl FromRef<ProgressState> for PgPool {
    fn from_ref(state: &ProgressState) -> Self {
        state.pool.clone()
    }
}

/// Why a progress request is refused. `http::error` maps each case to a code.
#[derive(Debug, thiserror::Error)]
pub enum ProgressError {
    #[error("invalid request: {0}")]
    InvalidRequest(String),
    /// The batch was made before the account's last reset; `epoch` is the account's.
    #[error("the progress was reset: its epoch is {epoch}")]
    Reset { epoch: i32 },
    #[error("database error: {0}")]
    Database(#[from] sqlx::Error),
}

impl From<JsonRejection> for ProgressError {
    fn from(rejection: JsonRejection) -> Self {
        Self::InvalidRequest(rejection.body_text())
    }
}
