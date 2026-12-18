//! `/v1/admin/*`: for the addresses of `SOUFFLE_ADMIN_EMAILS` only. What people wrote is read from the back office
//! alone (`web_session::WebAdmin`); the numbers, also with a session of the app (`access::Admin`).

use axum::extract::rejection::{JsonRejection, PathRejection, QueryRejection};
use axum::extract::{Path, Query, State};
use axum::http::StatusCode;
use axum::http::header::SET_COOKIE;
use axum::middleware::from_fn_with_state;
use axum::response::IntoResponse;
use axum::routing::{get, post};
use axum::{Extension, Json, Router};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

use super::AdminState;
use super::access::Admin;
use super::error::AdminError;
use super::feedback::{self, Inbox};
use super::invitations;
use super::people::{self, People};
use super::performance::{self, Performance};
use super::reply::{self, Reply};
use super::sign_in;
use super::stats::{self, Period, Stats};
use super::web_session::{self, WebAdmin};
use crate::auth::address::Address;
use crate::auth::error::AuthError;
use crate::auth::limits::ClientIp;
use crate::auth::routes::{bounded, six_digits};

pub fn api(state: AdminState) -> Router {
    Router::new()
        .route("/admin/link", post(send_code))
        .route("/admin/session", post(open).delete(close))
        .route("/admin/stats", get(stats))
        .route("/admin/people", get(people))
        .route("/admin/performance", get(performance))
        .route("/admin/feedback", get(inbox))
        .route("/admin/feedback/{id}/settle", post(settle))
        .route("/admin/feedback/{id}/reply", post(send_reply))
        .route("/admin/invitations", get(invitations::list).post(invitations::make))
        .layer(from_fn_with_state(state.clone(), web_session::guard))
        .with_state(state)
}

#[derive(Deserialize)]
struct LinkRequest {
    email: String,
}

#[derive(Serialize)]
struct LinkAnswer {
    request_id: Uuid,
}

/// Always 202 with the same body, whether the address is an admin's or not.
async fn send_code(
    State(state): State<AdminState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    payload: Result<Json<LinkRequest>, JsonRejection>,
) -> Result<(StatusCode, Json<LinkAnswer>), AdminError> {
    let Json(request) = payload.map_err(AuthError::from)?;
    let address = Address::parse(&request.email)
        .ok_or_else(|| AdminError::InvalidRequest("email is not an address".to_owned()))?;
    if !state.limits.asks(&address, ip) {
        return Err(AuthError::RateLimited.into());
    }
    let request_id = sign_in::send_code(&state, address);
    Ok((StatusCode::ACCEPTED, Json(LinkAnswer { request_id })))
}

#[derive(Deserialize)]
struct SessionRequest {
    request_id: Uuid,
    code: String,
}

async fn open(
    State(state): State<AdminState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    payload: Result<Json<SessionRequest>, JsonRejection>,
) -> Result<impl IntoResponse, AdminError> {
    let Json(request) = payload.map_err(AuthError::from)?;
    if !state.limits.sign_in(ip) {
        return Err(AuthError::RateLimited.into());
    }
    let code = six_digits(&request.code)?;
    let cookie = sign_in::open_with_code(&state, request.request_id, code).await?;
    Ok((StatusCode::NO_CONTENT, [(SET_COOKIE, cookie)]))
}

async fn close(State(state): State<AdminState>, admin: WebAdmin) -> Result<impl IntoResponse, AdminError> {
    let cookie = web_session::close(&state.pool, &admin.token).await?;
    Ok((StatusCode::NO_CONTENT, [(SET_COOKIE, cookie)]))
}

#[derive(Deserialize)]
struct PeriodQuery {
    from: String,
    to: String,
}

async fn stats(
    _: Admin,
    State(state): State<AdminState>,
    query: Result<Query<PeriodQuery>, QueryRejection>,
) -> Result<Json<Stats>, AdminError> {
    let period = period(query)?;
    Ok(Json(stats::read(&state, &period, OffsetDateTime::now_utc()).await?))
}

fn period(query: Result<Query<PeriodQuery>, QueryRejection>) -> Result<Period, AdminError> {
    let Query(query) = query.map_err(|rejection| AdminError::InvalidRequest(rejection.body_text()))?;
    Period::parse(&query.from, &query.to).map_err(AdminError::InvalidRequest)
}

async fn people(_: WebAdmin, State(state): State<AdminState>) -> Result<Json<People>, AdminError> {
    Ok(Json(people::read(&state, OffsetDateTime::now_utc()).await?))
}

async fn performance(
    _: WebAdmin,
    State(state): State<AdminState>,
    query: Result<Query<PeriodQuery>, QueryRejection>,
) -> Result<Json<Performance>, AdminError> {
    Ok(Json(performance::read(&state.pool, &period(query)?).await?))
}

async fn inbox(_: WebAdmin, State(state): State<AdminState>) -> Result<Json<Inbox>, AdminError> {
    Ok(Json(feedback::read(&state.pool, OffsetDateTime::now_utc()).await?))
}

async fn settle(
    _: WebAdmin,
    State(state): State<AdminState>,
    id: Result<Path<Uuid>, PathRejection>,
) -> Result<StatusCode, AdminError> {
    let Path(id) = id.map_err(|rejection| AdminError::InvalidRequest(rejection.body_text()))?;
    if crate::feedback::record::settle(&state.pool, id).await? {
        Ok(StatusCode::NO_CONTENT)
    } else {
        Err(AdminError::NotFound)
    }
}

#[derive(Deserialize)]
struct ReplyRequest {
    body: String,
}

/// 201 with the answer as kept; nothing kept when the e-mail did not leave.
async fn send_reply(
    admin: WebAdmin,
    State(state): State<AdminState>,
    id: Result<Path<Uuid>, PathRejection>,
    payload: Result<Json<ReplyRequest>, JsonRejection>,
) -> Result<(StatusCode, Json<Reply>), AdminError> {
    let Path(id) = id.map_err(|rejection| AdminError::InvalidRequest(rejection.body_text()))?;
    let Json(request) = payload.map_err(AuthError::from)?;
    let body = bounded(&request.body, "body", reply::MAX_CHARS)?;
    let sent = reply::send(&state, id, body, &admin.mailbox).await?;
    Ok((StatusCode::CREATED, Json(sent)))
}
