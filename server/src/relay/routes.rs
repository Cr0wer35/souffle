//! The relay's routes, for signed-in accounts only (`caller`).

use axum::Router;
use axum::extract::DefaultBodyLimit;
use axum::middleware::from_fn;
use axum::routing::post;

use super::RelayState;
use super::allowlist::MAX_BODY_BYTES;
use super::{messages, server_timing, transcription};

pub fn api(state: RelayState) -> Router {
    let body_limit = DefaultBodyLimit::max(MAX_BODY_BYTES);
    let timed = from_fn(server_timing::say);
    Router::new()
        .route("/transcription/token", post(transcription::token).layer(timed.clone()))
        .route("/transcription/usage", post(transcription::usage))
        .route("/messages", post(messages::relay).layer(body_limit).layer(timed))
        .with_state(state)
}
