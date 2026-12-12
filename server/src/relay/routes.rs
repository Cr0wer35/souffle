//! `/v1/transcription/token`, `/v1/transcription/usage` and `/v1/messages`, for signed-in accounts only.

use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use axum::{Json, Router};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use time::OffsetDateTime;
use uuid::Uuid;

use super::RelayState;
use super::allowlist::{self, AllowedRequest};
use super::anthropic::AnswerUsage;
use super::elevenlabs::TOKEN_LIFETIME;
use super::error::RelayError;
use crate::auth::account;
use crate::auth::session::SignedIn;
use crate::usage::quota::{self, Access, Today};
use crate::usage::record::{self, MessagesUsage, Report, Status, Stream};
use crate::usage::today;

pub fn api(state: RelayState) -> Router {
    Router::new()
        .route("/transcription/token", post(transcription_token))
        .route("/transcription/usage", post(transcription_usage))
        .route("/messages", post(messages))
        .with_state(state)
}

/// A dictation is short; a meeting socket must outlast the meeting so the cap never forces a reconnection.
fn socket_cap(stream: Stream) -> u32 {
    match stream {
        Stream::Dictation => 600,
        Stream::MeetingMic | Stream::MeetingSystem => 4 * 3600,
    }
}

#[derive(Deserialize)]
struct TokenRequest {
    purpose: Stream,
}

#[derive(Serialize)]
struct TokenAnswer {
    token_id: Uuid,
    token: String,
    #[serde(with = "time::serde::rfc3339")]
    expires_at: OffsetDateTime,
    max_seconds: u32,
}

async fn transcription_token(
    State(state): State<RelayState>,
    signed_in: SignedIn,
    payload: Result<Json<TokenRequest>, JsonRejection>,
) -> Result<Json<TokenAnswer>, RelayError> {
    let Json(TokenRequest { purpose: stream }) = payload?;
    let account_id = signed_in.account_id;
    let now = OffsetDateTime::now_utc();
    let (access, today) = standing(&state, account_id, now).await?;
    let allowed = quota::transcription_seconds(access, &today, &state.quotas, stream, socket_cap(stream), now);
    let max_seconds = match allowed {
        Ok(seconds) => seconds,
        Err(refusal) => {
            record::transcription_token(&state.pool, account_id, stream, None, Status::from(&refusal)).await?;
            return Err(RelayError::Refused(refusal));
        }
    };
    // The app sends only a purpose: whatever ElevenLabs refuses is our configuration, never `invalid_request`.
    let minted = state.elevenlabs.mint_realtime_token(max_seconds).await;
    let status = if minted.is_ok() {
        Status::Ok
    } else {
        Status::UpstreamUnavailable
    };
    let seconds_allowed = i32::try_from(max_seconds).expect("caps fit in i32");
    let token_id = record::transcription_token(&state.pool, account_id, stream, Some(seconds_allowed), status).await?;
    Ok(Json(TokenAnswer {
        token_id,
        token: minted.map_err(RelayError::UpstreamUnavailable)?,
        expires_at: now + TOKEN_LIFETIME,
        max_seconds,
    }))
}

/// The plan and today's usage of the account, read before any provider call.
async fn standing(state: &RelayState, account_id: Uuid, now: OffsetDateTime) -> Result<(Access, Today), RelayError> {
    // La session vient d'être lue et part avec le compte : un compte absent ici est une erreur interne.
    let account = account::find(&state.pool, account_id)
        .await?
        .ok_or(sqlx::Error::RowNotFound)?;
    let today = today::read(&state.pool, account_id, now).await?;
    Ok((Access::of(&account.plan, account.trial_ends_at), today))
}

#[derive(Deserialize)]
struct UsageReport {
    token_id: Uuid,
    seconds: f64,
}

async fn transcription_usage(
    State(state): State<RelayState>,
    signed_in: SignedIn,
    payload: Result<Json<UsageReport>, JsonRejection>,
) -> Result<StatusCode, RelayError> {
    let Json(report) = payload?;
    if !report.seconds.is_finite() || report.seconds < 0.0 {
        return Err(RelayError::InvalidRequest(
            "seconds must be a positive number".to_owned(),
        ));
    }
    match record::report_seconds(&state.pool, signed_in.account_id, report.token_id, report.seconds).await? {
        Report::Kept => Ok(StatusCode::NO_CONTENT),
        Report::UnknownToken => Err(RelayError::InvalidRequest("unknown token_id".to_owned())),
    }
}

async fn messages(
    State(state): State<RelayState>,
    signed_in: SignedIn,
    headers: HeaderMap,
    payload: Result<Json<Value>, JsonRejection>,
) -> Result<Response, RelayError> {
    let Json(body) = payload?;
    let account_id = signed_in.account_id;
    let beta = match headers.get("anthropic-beta").map(|value| value.to_str()) {
        Some(Err(_)) => return Err(RelayError::InvalidRequest("anthropic-beta is not text".to_owned())),
        Some(Ok(value)) => Some(value),
        None => None,
    };
    let allowed = match allowlist::check(body, beta, &account_id.to_string()) {
        Ok(allowed) => allowed,
        Err(reason) => {
            record_messages(
                &state,
                account_id,
                None,
                &AnswerUsage::default(),
                Status::InvalidRequest,
            )
            .await?;
            return Err(RelayError::InvalidRequest(reason));
        }
    };
    let now = OffsetDateTime::now_utc();
    let (access, today) = standing(&state, account_id, now).await?;
    if let Err(refusal) = quota::messages(access, &today, &state.quotas, now) {
        let status = Status::from(&refusal);
        record_messages(
            &state,
            account_id,
            Some(&allowed.model),
            &AnswerUsage::default(),
            status,
        )
        .await?;
        return Err(RelayError::Refused(refusal));
    }
    forward(&state, account_id, &allowed).await
}

async fn forward(state: &RelayState, account_id: Uuid, allowed: &AllowedRequest) -> Result<Response, RelayError> {
    match state.anthropic.forward(allowed).await {
        Ok(answer) => {
            let usage = AnswerUsage::of(&answer);
            // La réponse est déjà payée : elle part même si sa ligne d'usage ne s'écrit pas.
            if let Err(error) = record_messages(state, account_id, Some(&allowed.model), &usage, Status::Ok).await {
                tracing::error!(error = %error, "usage row lost for an answer already paid for");
            }
            Ok(([(header::CONTENT_TYPE, "application/json")], answer).into_response())
        }
        Err(failure) => {
            let status = if failure.is_bad_request() {
                Status::InvalidRequest
            } else {
                Status::UpstreamUnavailable
            };
            record_messages(state, account_id, Some(&allowed.model), &AnswerUsage::default(), status).await?;
            Err(failure.into())
        }
    }
}

/// The quota prices the model that answered, which a fallback may have changed.
async fn record_messages(
    state: &RelayState,
    account_id: Uuid,
    requested_model: Option<&str>,
    usage: &AnswerUsage,
    status: Status,
) -> Result<(), sqlx::Error> {
    let model = usage.model.as_deref().or(requested_model);
    let usage = MessagesUsage {
        model,
        input_tokens: usage.usage.input_tokens,
        output_tokens: usage.usage.output_tokens,
        status,
    };
    record::messages(&state.pool, account_id, usage).await
}
