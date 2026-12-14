//! `GET /health`: up, and able to reach the database. Read by Docker, Caddy and the uptime probe.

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
