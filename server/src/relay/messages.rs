//! `/v1/messages`: the checks before a text call.

use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::HeaderMap;
use axum::response::Response;
use axum::{Extension, Json};
use serde_json::Value;
use time::OffsetDateTime;
use uuid::Uuid;

use super::RelayState;
use super::allowlist::{self, AllowedRequest};
use super::answer_usage;
use super::caller::Caller;
use super::error::RelayError;
use super::server_timing::ProviderTime;
use super::standing::{self, Standing};
use super::text_call::TextCall;
use crate::usage::quota;
use crate::usage::record::{self, Status};

pub async fn relay(
    State(state): State<RelayState>,
    caller: Caller,
    Extension(provider): Extension<ProviderTime>,
    headers: HeaderMap,
    payload: Result<Json<Value>, JsonRejection>,
) -> Result<Response, RelayError> {
    let Json(body) = payload?;
    let account_id = caller.account_id;
    let refused = async |model: Option<&str>, status| {
        let mut conn = state.pool.acquire().await?;
        record::text_refused(&mut conn, account_id, model, status).await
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
    let Some(slot) = state.text_calls.take(account_id, &request.model) else {
        refused(Some(&request.model), Status::RateLimited).await?;
        return Err(RelayError::TooManyCalls);
    };
    let id = reserve(&state, account_id, &request).await?;
    let call = TextCall {
        id,
        pool: state.pool,
        anthropic: state.anthropic,
        provider,
        request,
        slot,
    };
    call.run().await
}

/// Decides and writes the most the call can cost in one transaction, so that calls sent together, by one account or by
/// many, cannot pass the shared budget. Returns the id of its row.
async fn reserve(state: &RelayState, account_id: Uuid, request: &AllowedRequest) -> Result<Uuid, RelayError> {
    let mut tx = state.pool.begin().await?;
    let account = standing::locked_account(&mut tx, account_id).await?;
    let standing = Standing::read(&mut tx, &account, OffsetDateTime::now_utc()).await?;
    let at_most = answer_usage::at_most_microdollars(request);
    let decision = match standing.decide(&state.allowances, quota::messages, |()| at_most) {
        Ok(()) => {
            let id = record::text_started(&mut tx, account_id, standing.budget(), &request.model, at_most).await?;
            standing.allowed(&mut tx, account_id).await?;
            Ok(id)
        }
        Err(refusal) => {
            let status = standing::status(&refusal);
            record::text_refused(&mut tx, account_id, Some(&request.model), status).await?;
            Err(refusal)
        }
    };
    tx.commit().await?;
    decision.map_err(|refusal| state.refuse(refusal))
}
