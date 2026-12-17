//! `/v1/transcription/token` and `/v1/transcription/usage`: one single-use token per socket, reported once closed.

use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::StatusCode;
use axum::{Extension, Json};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

use super::RelayState;
use super::caller::Caller;
use super::elevenlabs::TOKEN_LIFETIME;
use super::error::RelayError;
use super::scribe_session::{self, Language, Settings};
use super::server_timing::ProviderTime;
use super::standing::{self, Standing};
use crate::usage::record::{self, Report, Stream, TokenDecision};
use crate::usage::{budget, quota};

/// How long one socket may last: it bounds what an app that lies about its seconds can take with one token. A dictation
/// is short; a meeting goes on over the next socket, without losing a word (`ScribeLiveSession` in the app).
fn socket_cap(stream: Stream) -> u32 {
    if stream.is_meeting() { 30 * 60 } else { 10 * 60 }
}

#[derive(Deserialize)]
pub struct TokenRequest {
    purpose: Stream,
    /// Chosen by the app: an answer lost on the way leaves a token it can still report.
    token_id: Uuid,
    /// Absent: found by ElevenLabs.
    language: Option<Language>,
    #[serde(default)]
    removes_fillers: bool,
}

#[derive(Serialize)]
pub struct TokenAnswer {
    token_id: Uuid,
    token: String,
    #[serde(with = "time::serde::rfc3339")]
    expires_at: OffsetDateTime,
    max_seconds: u32,
    /// What the app adds to the address of its socket. An app that does not know it decides by itself.
    settings: Settings,
}

pub async fn token(
    State(state): State<RelayState>,
    caller: Caller,
    Extension(provider): Extension<ProviderTime>,
    payload: Result<Json<TokenRequest>, JsonRejection>,
) -> Result<Json<TokenAnswer>, RelayError> {
    let Json(request) = payload?;
    let now = OffsetDateTime::now_utc();
    let max_seconds = reserve(&state, caller.account_id, &request, now).await?;
    // Nothing the app sends reaches ElevenLabs from here: what it refuses is our configuration, never `invalid_request`.
    let token = match provider.of(state.elevenlabs.mint_realtime_token(max_seconds)).await {
        Ok(token) => token,
        Err(failure) => {
            record::token_not_minted(&state.pool, request.token_id).await?;
            return Err(RelayError::UpstreamUnavailable(failure));
        }
    };
    Ok(Json(TokenAnswer {
        token_id: request.token_id,
        token,
        expires_at: now + TOKEN_LIFETIME,
        max_seconds,
        settings: scribe_session::settings(request.purpose, request.language, request.removes_fillers),
    }))
}

/// Decides and records the token's seconds in one transaction, the account locked: requests sent at once are
/// decided one after the other and cannot hand out more than the limit.
async fn reserve(
    state: &RelayState,
    account_id: Uuid,
    request: &TokenRequest,
    now: OffsetDateTime,
) -> Result<u32, RelayError> {
    let stream = request.purpose;
    let mut tx = state.pool.begin().await?;
    let account = standing::locked_account(&mut tx, account_id).await?;
    let standing = Standing::read(&mut tx, &account, now).await?;
    let decision = standing.decide(
        &state.allowances,
        |limits, used| quota::transcription_seconds(limits, used, stream, socket_cap(stream)),
        |seconds| budget::token_microdollars(stream, *seconds, None),
    );
    let recorded = match &decision {
        Ok(seconds) => TokenDecision::Granted {
            seconds: *seconds,
            budget: standing.budget(),
        },
        Err(refusal) => TokenDecision::Refused(standing::status(refusal)),
    };
    if !record::transcription_token(&mut tx, request.token_id, account_id, stream, recorded).await? {
        return Err(RelayError::InvalidRequest("token_id already used".to_owned()));
    }
    if decision.is_ok() {
        standing.allowed(&mut tx, account_id).await?;
    }
    tx.commit().await?;
    decision.map_err(|refusal| state.refuse(refusal))
}

#[derive(Deserialize)]
pub struct UsageReport {
    token_id: Uuid,
    seconds: f64,
}

pub async fn usage(
    State(state): State<RelayState>,
    caller: Caller,
    payload: Result<Json<UsageReport>, JsonRejection>,
) -> Result<StatusCode, RelayError> {
    let Json(report) = payload?;
    if !report.seconds.is_finite() || report.seconds < 0.0 {
        return Err(RelayError::InvalidRequest(
            "seconds must be a positive number".to_owned(),
        ));
    }
    match record::report_seconds(&state.pool, caller.account_id, report.token_id, report.seconds).await? {
        Report::Kept => Ok(StatusCode::NO_CONTENT),
        Report::UnknownToken => Err(RelayError::InvalidRequest("unknown token_id".to_owned())),
    }
}
