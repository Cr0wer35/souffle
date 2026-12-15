//! `POST /v1/feedback`: signed in, or without an account (their own keys) with an address to answer if they give one.
//! A session that is sent must be live: a wrong one is refused, never taken for no account.

use axum::Extension;
use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::StatusCode;
use axum::routing::post;
use axum::{Json, Router};
use serde::Deserialize;

use super::FeedbackState;
use super::record::{self, DICTATION_MAX, Dictation, Feedback, Kind};
use crate::auth::address::Address;
use crate::auth::error::AuthError;
use crate::auth::limits::ClientIp;
use crate::auth::routes::bounded;
use crate::auth::session::SignedIn;

pub fn api(state: FeedbackState) -> Router {
    Router::new().route("/feedback", post(send)).with_state(state)
}

#[derive(Deserialize)]
struct FeedbackBody {
    kind: Kind,
    #[serde(default)]
    message: String,
    /// The three texts of a dictation; read for that kind only.
    heard: Option<String>,
    written: Option<String>,
    expected: Option<String>,
    app_version: String,
    os_version: String,
    /// Without an account only; may be missing.
    reply_to: Option<String>,
}

async fn send(
    State(state): State<FeedbackState>,
    signed_in: Option<SignedIn>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    payload: Result<Json<FeedbackBody>, JsonRejection>,
) -> Result<StatusCode, AuthError> {
    let Json(body) = payload?;
    let (message, dictation) = match body.kind {
        Kind::Dictation => {
            let written = bounded(body.written.as_deref().unwrap_or_default(), "written", DICTATION_MAX)?;
            let heard = optional(body.heard.as_deref(), "heard", DICTATION_MAX)?;
            let expected = optional(body.expected.as_deref(), "expected", 2000)?;
            (expected.unwrap_or_default(), Some(Dictation { heard, written }))
        }
        Kind::Bug | Kind::Idea | Kind::Love => (bounded(&body.message, "message", 2000)?, None),
    };
    let reply_to = match (&signed_in, body.reply_to.as_deref().filter(|raw| !raw.trim().is_empty())) {
        (None, Some(raw)) => Some(
            Address::parse(raw)
                .ok_or_else(|| AuthError::InvalidRequest("reply_to is not an address".to_owned()))?
                .email,
        ),
        _ => None,
    };
    if signed_in.is_none() && !state.anonymous.allow(ip) {
        return Err(AuthError::RateLimited);
    }
    let feedback = Feedback {
        account_id: signed_in.map(|signed_in| signed_in.account_id),
        reply_to: reply_to.as_deref(),
        kind: body.kind,
        message,
        dictation,
        app_version: bounded(&body.app_version, "app_version", 32)?,
        os_version: bounded(&body.os_version, "os_version", 32)?,
    };
    if !record::add(&state.pool, feedback).await? {
        return Err(AuthError::RateLimited);
    }
    state.alerts.feedback_arrived();
    Ok(StatusCode::CREATED)
}

/// Blank counts as missing.
fn optional<'a>(value: Option<&'a str>, field: &str, max_chars: usize) -> Result<Option<&'a str>, AuthError> {
    let value = value.filter(|value| !value.trim().is_empty());
    value.map(|value| bounded(value, field, max_chars)).transpose()
}
