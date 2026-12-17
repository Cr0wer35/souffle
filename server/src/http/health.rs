//! `GET /health`: up, and able to reach the database. Read after each update, and by an uptime probe when there is one.
//! `GET /live`: up. Read by Docker: a proxy drops an unhealthy container and would answer its own 404 instead of our 503.

use std::time::Duration;

use axum::extract::State;
use axum::http::StatusCode;
use sqlx::PgPool;

/// Shorter than the probes' own patience: a stuck database is an answer, not a silence.
const PATIENCE: Duration = Duration::from_secs(2);

pub async fn check(State(pool): State<PgPool>) -> (StatusCode, &'static str) {
    match tokio::time::timeout(PATIENCE, sqlx::query("SELECT 1").execute(&pool)).await {
        Ok(Ok(_)) => (StatusCode::OK, "ok"),
        Ok(Err(_)) | Err(_) => (StatusCode::SERVICE_UNAVAILABLE, "database unavailable"),
    }
}

pub async fn live() -> &'static str {
    "ok"
}
