//! `/v1/transcription/token`, `/v1/transcription/usage` and `/v1/messages`, for signed-in accounts only.

use axum::extract::rejection::JsonRejection;
use axum::extract::{DefaultBodyLimit, State};
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use axum::{Json, Router};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sqlx::PgConnection;
use time::OffsetDateTime;
use uuid::Uuid;

use super::RelayState;
use super::allowlist::{self, AllowedRequest};
use super::answer_usage::AnswerUsage;
use super::elevenlabs::TOKEN_LIFETIME;
use super::error::{RelayError, UpstreamFailure};
use super::in_flight::Slot;
use super::streaming;
use crate::auth::account;
use crate::auth::session::SignedIn;
use crate::usage::quota::{self, Access, Refusal, Today};
use crate::usage::record::{self, MessagesUsage, Report, Status, Stream};
use crate::usage::today;

pub fn api(state: RelayState) -> Router {
    Router::new()
        .route("/transcription/token", post(transcription_token))
        .route("/transcription/usage", post(transcription_usage))
        .route(
            "/messages",
            post(messages).layer(DefaultBodyLimit::max(allowlist::MAX_BODY_BYTES)),
        )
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
    /// Chosen by the app: an answer lost on the way leaves a token it can still report.
    token_id: Uuid,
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
    let Json(TokenRequest {
        purpose: stream,
        token_id,
    }) = payload?;
    let now = OffsetDateTime::now_utc();
    let max_seconds = reserve(&state, signed_in.account_id, token_id, stream, now).await?;
    // The app sends only a purpose: whatever ElevenLabs refuses is our configuration, never `invalid_request`.
    let token = match state.elevenlabs.mint_realtime_token(max_seconds).await {
        Ok(token) => token,
        Err(failure) => {
            record::token_not_minted(&state.pool, token_id).await?;
            return Err(RelayError::UpstreamUnavailable(failure));
        }
    };
    Ok(Json(TokenAnswer {
        token_id,
        token,
        expires_at: now + TOKEN_LIFETIME,
        max_seconds,
    }))
}

/// Decides and records the token's seconds in one transaction, the account locked: requests sent at once are
/// decided one after the other and cannot hand out more than the day.
async fn reserve(
    state: &RelayState,
    account_id: Uuid,
    token_id: Uuid,
    stream: Stream,
    now: OffsetDateTime,
) -> Result<u32, RelayError> {
    let mut tx = state.pool.begin().await?;
    let (access, today) = standing(&mut tx, account_id, now, Lock::ForUpdate).await?;
    let decision = quota::transcription_seconds(access, &today, &state.quotas, stream, socket_cap(stream), now);
    let (seconds_allowed, status) = match &decision {
        Ok(seconds) => (Some(i32::try_from(*seconds).expect("caps fit in i32")), Status::Ok),
        Err(refusal) => (None, refusal_status(refusal)),
    };
    if !record::transcription_token(&mut tx, token_id, account_id, stream, seconds_allowed, status).await? {
        return Err(RelayError::InvalidRequest("token_id already used".to_owned()));
    }
    tx.commit().await?;
    decision.map_err(RelayError::Refused)
}

enum Lock {
    ForUpdate,
    None,
}

/// The plan and today's usage of the account, read before any provider call.
async fn standing(
    conn: &mut PgConnection,
    account_id: Uuid,
    now: OffsetDateTime,
    lock: Lock,
) -> Result<(Access, Today), RelayError> {
    let account = match lock {
        Lock::ForUpdate => account::find_for_update(conn, account_id).await?,
        Lock::None => account::find(&mut *conn, account_id).await?,
    };
    // La session vient d'être lue et part avec le compte : un compte absent ici est une erreur interne.
    let account = account.ok_or(sqlx::Error::RowNotFound)?;
    let today = today::read(conn, account_id, now).await?;
    Ok((Access::of(&account.plan, account.trial_ends_at), today))
}

fn refusal_status(refusal: &Refusal) -> Status {
    match refusal {
        Refusal::TrialOver => Status::TrialOver,
        Refusal::DailyLimitReached { .. } => Status::DailyLimitReached,
        Refusal::TooManyActiveMeetings => Status::RateLimited,
    }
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
    let Some(slot) = state.text_calls.take(account_id) else {
        record_messages(
            &state,
            account_id,
            Some(&allowed.model),
            &AnswerUsage::default(),
            Status::RateLimited,
        )
        .await?;
        return Err(RelayError::TooManyCalls);
    };
    let now = OffsetDateTime::now_utc();
    let (access, today) = standing(&mut *state.pool.acquire().await?, account_id, now, Lock::None).await?;
    if let Err(refusal) = quota::messages(access, &today, &state.quotas, now) {
        let status = refusal_status(&refusal);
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
    if allowed.streams {
        stream(state, account_id, allowed, slot).await
    } else {
        forward(&state, account_id, &allowed).await
    }
}

async fn forward(state: &RelayState, account_id: Uuid, allowed: &AllowedRequest) -> Result<Response, RelayError> {
    match state.anthropic.forward(allowed).await {
        Ok(answer) => {
            record_answer(state, account_id, &allowed.model, &AnswerUsage::of(&answer)).await;
            Ok(([(header::CONTENT_TYPE, "application/json")], answer).into_response())
        }
        Err(failure) => Err(refused_upstream(state, account_id, &allowed.model, failure).await?),
    }
}

/// The slot is held until the provider is done, not until the app has left: leaving and asking again must not run
/// more calls than allowed.
async fn stream(
    state: RelayState,
    account_id: Uuid,
    allowed: AllowedRequest,
    slot: Slot,
) -> Result<Response, RelayError> {
    let upstream = match state.anthropic.open(&allowed).await {
        Ok(upstream) => upstream,
        Err(failure) => return Err(refused_upstream(&state, account_id, &allowed.model, failure).await?),
    };
    let body = streaming::pass_on(upstream, async move |usage| {
        record_answer(&state, account_id, &allowed.model, &usage).await;
        drop(slot);
    });
    let headers = [
        (header::CONTENT_TYPE, "text/event-stream; charset=utf-8"),
        // Caddy laisse alors passer tel quel : compresser des morceaux de vingt octets les alourdit.
        (header::CACHE_CONTROL, "no-cache, no-transform"),
    ];
    Ok((headers, body).into_response())
}

/// An answer already paid for goes out even if its usage row cannot be written.
async fn record_answer(state: &RelayState, account_id: Uuid, model: &str, usage: &AnswerUsage) {
    if let Err(error) = record_messages(state, account_id, Some(model), usage, Status::Ok).await {
        tracing::error!(error = %error, "usage row lost for an answer already paid for");
    }
}

/// Records the failure and gives back what the app is told.
async fn refused_upstream(
    state: &RelayState,
    account_id: Uuid,
    model: &str,
    failure: UpstreamFailure,
) -> Result<RelayError, sqlx::Error> {
    let status = if failure.is_bad_request() {
        Status::InvalidRequest
    } else {
        Status::UpstreamUnavailable
    };
    record_messages(state, account_id, Some(model), &AnswerUsage::default(), status).await?;
    Ok(failure.into())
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
        input_tokens: usage.billed_input(),
        output_tokens: usage.usage.output_tokens,
        status,
    };
    record::messages(&state.pool, account_id, usage).await
}
