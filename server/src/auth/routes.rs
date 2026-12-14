//! `/v1/auth/*`, `/v1/session`, `/v1/me` and the `/auth/open` page.

use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::StatusCode;
use axum::routing::{delete, get, post};
use axum::{Extension, Json, Router};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

use super::account::{self, AccountShown};
use super::address::Address;
use super::error::AuthError;
use super::limits::{ClientIp, LinkRefusal};
use super::magic_link::{self, Proof};
use super::session::{self, NewSession, SignedIn};
use super::{AuthState, open_page, secret};
use crate::alert::Alert;
use crate::email::sign_in::sign_in_email;
use crate::usage::summary::Summary;
use crate::usage::today;

pub fn api(state: AuthState) -> Router {
    Router::new()
        .route("/auth/link", post(request_link))
        .route("/auth/session", post(open_session))
        .route("/session", delete(sign_out))
        .route("/me", get(me).delete(delete_me))
        .with_state(state)
}

/// Opened from the e-mail in a browser: no `X-Souffle-Version` there.
pub fn pages() -> Router {
    Router::new().route("/auth/open", get(open_page::show))
}

#[derive(Deserialize)]
struct LinkRequest {
    email: String,
}

#[derive(Serialize)]
struct LinkAnswer {
    /// To send back with the code of this e-mail.
    request_id: Uuid,
}

/// Always 202 with the same body, whether the address has an account or not.
async fn request_link(
    State(state): State<AuthState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    payload: Result<Json<LinkRequest>, JsonRejection>,
) -> Result<(StatusCode, Json<LinkAnswer>), AuthError> {
    let Json(request) = payload?;
    let address = Address::parse(&request.email)
        .ok_or_else(|| AuthError::InvalidRequest("email is not an address".to_owned()))?;
    if let Err(refusal) = state.limits.link(&address, ip) {
        if refusal == LinkRefusal::NoMailLeft {
            state.alerts.raise(Alert::NoMailLeft);
        }
        return Err(AuthError::RateLimited);
    }
    let issued = magic_link::issue(&state.pool, &address, Uuid::new_v4()).await?;
    let link = format!("{}/auth/open?token={}", state.public_url, issued.token);
    let email = sign_in_email(&address.email, &link, &issued.code);
    state.mailer.send(&email).await?;
    let answer = LinkAnswer {
        request_id: issued.request_id,
    };
    Ok((StatusCode::ACCEPTED, Json(answer)))
}

#[derive(Deserialize)]
struct SessionRequest {
    #[serde(flatten)]
    proof: ProofBody,
    device_name: String,
    app_version: String,
}

#[derive(Deserialize)]
#[serde(untagged)]
enum ProofBody {
    Link { token: String },
    Code { request_id: Uuid, code: String },
}

impl ProofBody {
    fn into_proof(self) -> Result<Proof, AuthError> {
        match self {
            Self::Link { token } if secret::is_token(&token) => Ok(Proof::Link { token }),
            Self::Link { .. } => Err(AuthError::InvalidLink),
            Self::Code { request_id, code } => Ok(Proof::Code {
                request_id,
                code: six_digits(&code)?,
            }),
        }
    }
}

/// The code as typed, with or without spaces.
pub fn six_digits(typed: &str) -> Result<String, AuthError> {
    let code: String = typed.chars().filter(|c| !c.is_whitespace()).collect();
    if code.len() != 6 || !code.bytes().all(|byte| byte.is_ascii_digit()) {
        return Err(AuthError::InvalidRequest("code must be 6 digits".to_owned()));
    }
    Ok(code)
}

#[derive(Serialize)]
struct SessionResponse {
    session: String,
    account: AccountShown,
}

async fn open_session(
    State(state): State<AuthState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    payload: Result<Json<SessionRequest>, JsonRejection>,
) -> Result<Json<SessionResponse>, AuthError> {
    let Json(request) = payload?;
    if !state.limits.sign_in(ip) {
        return Err(AuthError::RateLimited);
    }
    let proof = request.proof.into_proof()?;
    let device_name = bounded(&request.device_name, "device_name", 100)?;
    let app_version = bounded(&request.app_version, "app_version", 32)?;
    // Hors transaction : un code faux doit rester compté même si la suite échoue.
    let address = magic_link::redeem(&state.pool, &proof).await?;
    let mut tx = state.pool.begin().await?;
    let account = match account::find_by_mailbox(&mut *tx, &address.mailbox).await? {
        Some(account) => account,
        None if state.limits.new_account(ip) => account::create(&mut tx, &state.history_key, &address).await?,
        None => return Err(AuthError::RateLimited),
    };
    let new_session = NewSession {
        account_id: account.id,
        device_name,
        app_version,
    };
    let session = session::open(&mut tx, new_session).await?;
    tx.commit().await?;
    let account = account.shown(OffsetDateTime::now_utc());
    Ok(Json(SessionResponse { session, account }))
}

/// Trimmed, not empty and not too long. Postgres keeps no NUL in a text.
pub fn bounded<'a>(value: &'a str, field: &str, max_chars: usize) -> Result<&'a str, AuthError> {
    let value = value.trim();
    if value.is_empty() || value.contains('\0') || value.chars().count() > max_chars {
        return Err(AuthError::InvalidRequest(format!(
            "{field} must be 1 to {max_chars} characters"
        )));
    }
    Ok(value)
}

#[derive(Serialize)]
struct Me {
    #[serde(flatten)]
    account: AccountShown,
    #[serde(flatten)]
    usage: Summary,
}

/// The account, its trial and today's usage against the allowances in force (read from the configuration).
async fn me(State(state): State<AuthState>, signed_in: SignedIn) -> Result<Json<Me>, AuthError> {
    let account = account::find(&state.pool, signed_in.account_id)
        .await?
        .ok_or(AuthError::SignedOut)?;
    let now = OffsetDateTime::now_utc();
    let today = today::read(&mut *state.pool.acquire().await?, account.id, now).await?;
    let usage = Summary::of(account.access(now), &today, &state.allowances, now);
    let account = account.shown(now);
    Ok(Json(Me { account, usage }))
}

async fn sign_out(State(state): State<AuthState>, signed_in: SignedIn) -> Result<StatusCode, AuthError> {
    session::close(&state.pool, &signed_in.token).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn delete_me(State(state): State<AuthState>, signed_in: SignedIn) -> Result<StatusCode, AuthError> {
    account::delete(&state.pool, &state.history_key, signed_in.account_id).await?;
    Ok(StatusCode::NO_CONTENT)
}
