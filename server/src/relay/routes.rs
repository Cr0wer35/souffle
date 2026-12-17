//! The relay's routes, for signed-in accounts only (`caller`).

use axum::Router;
use axum::extract::DefaultBodyLimit;
use axum::routing::post;

use super::RelayState;
use super::allowlist::MAX_BODY_BYTES;
use super::{messages, transcription};

pub fn api(state: RelayState) -> Router {
    let body_limit = DefaultBodyLimit::max(MAX_BODY_BYTES);
    Router::new()
        .route("/transcription/token", post(transcription::token))
        .route("/transcription/usage", post(transcription::usage))
        .route("/messages", post(messages::relay).layer(body_limit))
        .with_state(state)
}
