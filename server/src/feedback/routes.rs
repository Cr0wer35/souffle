//! `POST /v1/feedback`: from a signed-in person only.

use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::StatusCode;
use axum::routing::post;
use axum::{Json, Router};
use serde::Deserialize;

use super::FeedbackState;
use super::record::{self, Feedback, Kind};
use crate::alert::Alert;
use crate::auth::error::AuthError;
use crate::auth::routes::bounded;
use crate::auth::session::SignedIn;

pub fn api(state: FeedbackState) -> Router {
    Router::new().route("/feedback", post(send)).with_state(state)
}

#[derive(Deserialize)]
struct FeedbackBody {
    kind: Kind,
    message: String,
    app_version: String,
    os_version: String,
}

async fn send(
    State(state): State<FeedbackState>,
    signed_in: SignedIn,
    payload: Result<Json<FeedbackBody>, JsonRejection>,
) -> Result<StatusCode, AuthError> {
    let Json(body) = payload?;
    let feedback = Feedback {
        account_id: signed_in.account_id,
        kind: body.kind,
        message: bounded(&body.message, "message", 2000)?,
        app_version: bounded(&body.app_version, "app_version", 32)?,
        os_version: bounded(&body.os_version, "os_version", 32)?,
    };
    if !record::add(&state.pool, feedback).await? {
        return Err(AuthError::RateLimited);
    }
    state.alerts.raise(Alert::FeedbackArrived);
    Ok(StatusCode::CREATED)
}
