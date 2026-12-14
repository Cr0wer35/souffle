//! `/v1/messages`: the checks before a text call.

use axum::Json;
use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::HeaderMap;
use axum::response::Response;
use serde_json::Value;
use time::OffsetDateTime;
use uuid::Uuid;

use super::RelayState;
use super::allowlist;
use super::caller::Caller;
use super::error::RelayError;
use super::standing::{self, Standing};
use super::text_call::TextCall;
use crate::auth::account;
use crate::usage::quota::{self, Refusal};
use crate::usage::record::{self, Status, TextUsage};

pub async fn relay(
    State(state): State<RelayState>,
    caller: Caller,
    headers: HeaderMap,
    payload: Result<Json<Value>, JsonRejection>,
) -> Result<Response, RelayError> {
    let Json(body) = payload?;
    let account_id = caller.account_id;
    let refused = async |model: Option<String>, status| {
        let usage = TextUsage {
            model,
            ..TextUsage::default()
        };
        record::messages(&state.pool, account_id, &usage, status).await
    };
    let beta = match headers.get("anthropic-beta").map(|value| value.to_str()) {
        Some(Err(_)) => return Err(RelayError::InvalidRequest("anthropic-beta is not text".to_owned())),
        Some(Ok(value)) => Some(value),
        None => None,
    };
    let request = match allowlist::check(body, beta, &account_id.to_string()) {
        Ok(request) => request,
        Err(reason) => {
            refused(None, Status::InvalidRequest).await?;
            return Err(RelayError::InvalidRequest(reason));
        }
    };
    let Some(slot) = state.text_calls.take(account_id) else {
        refused(Some(request.model), Status::RateLimited).await?;
        return Err(RelayError::TooManyCalls);
    };
    if let Err(refusal) = allowed(&state, account_id).await? {
        refused(Some(request.model), standing::status(&refusal)).await?;
        return Err(state.refuse(refusal));
    }
    let call = TextCall {
        pool: state.pool,
        anthropic: state.anthropic,
        account_id,
        request,
        slot,
    };
    call.run().await
}

async fn allowed(state: &RelayState, account_id: Uuid) -> Result<Result<(), Refusal>, RelayError> {
    let mut conn = state.pool.acquire().await?;
    let account = account::find(&mut *conn, account_id)
        .await?
        .ok_or(sqlx::Error::RowNotFound)?;
    let standing = Standing::read(&mut conn, &account, OffsetDateTime::now_utc()).await?;
    Ok(standing.decide(&state.allowances, quota::messages))
}
