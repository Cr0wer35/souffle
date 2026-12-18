//! `GET` and `DELETE /v1/me/progress`, `POST /v1/me/progress/batches`: signed-in accounts only, each its own.

use axum::extract::rejection::JsonRejection;
use axum::extract::{DefaultBodyLimit, State};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::{Deserialize, Serialize};
use time::{Date, OffsetDateTime};
use uuid::Uuid;

use super::record::{self, Sent, Total};
use super::shape::{self, BatchBody};
use super::{ProgressError, ProgressState};
use crate::auth::session::SignedIn;

/// A batch of 400 days, 50 styles and 100 badges weighs about 20 KB.
const BODY_MAX: usize = 64 * 1024;

pub fn api(state: ProgressState) -> Router {
    Router::new()
        .route("/me/progress", get(total).delete(reset))
        .route("/me/progress/batches", post(add))
        .layer(DefaultBodyLimit::max(BODY_MAX))
        .with_state(state)
}

/// Days and badges are checked against the UTC day.
fn today() -> Date {
    OffsetDateTime::now_utc().date()
}

async fn total(State(state): State<ProgressState>, signed_in: SignedIn) -> Result<Json<Total>, ProgressError> {
    Ok(Json(record::total(&state.pool, signed_in.account_id, today()).await?))
}

async fn add(
    State(state): State<ProgressState>,
    signed_in: SignedIn,
    payload: Result<Json<BatchBody>, JsonRejection>,
) -> Result<Json<Total>, ProgressError> {
    let Json(body) = payload?;
    let today = today();
    let batch = shape::check(body, today).map_err(ProgressError::InvalidRequest)?;
    match record::add(&state.pool, &state.history_key, signed_in.account_id, &batch, today).await? {
        Sent::Total(total) => Ok(Json(total)),
        Sent::Reset { epoch } => Err(ProgressError::Reset { epoch }),
        Sent::Limited => Err(ProgressError::RateLimited),
    }
}

/// Drawn by the Mac when the person resets, the same on each retry.
#[derive(Deserialize)]
struct ResetBody {
    id: Uuid,
}

/// The account's epoch after the reset.
#[derive(Serialize)]
struct Epoch {
    epoch: i32,
}

async fn reset(
    State(state): State<ProgressState>,
    signed_in: SignedIn,
    payload: Result<Json<ResetBody>, JsonRejection>,
) -> Result<Json<Epoch>, ProgressError> {
    let Json(ResetBody { id }) = payload?;
    let epoch = record::reset(&state.pool, signed_in.account_id, id).await?;
    Ok(Json(Epoch { epoch }))
}
