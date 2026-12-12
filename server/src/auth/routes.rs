//! `/v1/auth/*`, `/v1/session`, `/v1/me` and the `/auth/open` page.

use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::StatusCode;
use axum::routing::{delete, get, post};
use axum::{Extension, Json, Router};
use serde::{Deserialize, Serialize};

use super::account::{self, Account, normalize_email};
use super::error::AuthError;
use super::magic_link::{self, Proof};
use super::rate_limit::ClientIp;
use super::session::{self, NewSession, SignedIn};
use super::{AuthState, open_page, secret};
use crate::email::sign_in::sign_in_email;
use crate::usage::quota::{self, Access, Summary};
use crate::usage::today;
use time::OffsetDateTime;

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

/// Always 202 with an empty body, whether the address has an account or not.
async fn request_link(
    State(state): State<AuthState>,
    Extension(ClientIp(ip)): Extension<ClientIp>,
    payload: Result<Json<LinkRequest>, JsonRejection>,
) -> Result<StatusCode, AuthError> {
    let Json(request) = payload?;
    let email = normalize_email(&request.email)
        .ok_or_else(|| AuthError::InvalidRequest("email is not an address".to_owned()))?;
    if !state.limits.allow(&email, ip) {
        return Err(AuthError::RateLimited);
    }
    let issued = magic_link::issue(&state.pool, &email).await?;
    let link = format!("{}/auth/open?token={}", state.public_url, issued.token);
    state.mailer.send(&sign_in_email(&email, &link, &issued.code)).await?;
    Ok(StatusCode::ACCEPTED)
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
    Code { email: String, code: String },
}

impl ProofBody {
    fn into_proof(self) -> Result<Proof, AuthError> {
        match self {
            Self::Link { token } if secret::is_token(&token) => Ok(Proof::Link { token }),
            Self::Link { .. } => Err(AuthError::InvalidLink),
            Self::Code { email, code } => {
                let email = normalize_email(&email)
                    .ok_or_else(|| AuthError::InvalidRequest("email is not an address".to_owned()))?;
                let code: String = code.chars().filter(|c| !c.is_whitespace()).collect();
                if code.len() != 6 || !code.bytes().all(|byte| byte.is_ascii_digit()) {
                    return Err(AuthError::InvalidRequest("code must be 6 digits".to_owned()));
                }
                Ok(Proof::Code { email, code })
            }
        }
    }
}

#[derive(Serialize)]
struct SessionResponse {
    session: String,
    account: Account,
}

async fn open_session(
    State(state): State<AuthState>,
    payload: Result<Json<SessionRequest>, JsonRejection>,
) -> Result<Json<SessionResponse>, AuthError> {
    let Json(request) = payload?;
    let proof = request.proof.into_proof()?;
    let device_name = bounded(&request.device_name, "device_name", 100)?;
    let app_version = bounded(&request.app_version, "app_version", 32)?;
    // Hors transaction : un code faux doit rester compté même si la suite échoue.
    let email = magic_link::redeem(&state.pool, &proof).await?;
    let mut tx = state.pool.begin().await?;
    let account = account::find_or_create(&mut tx, &email).await?;
    let new_session = NewSession {
        account_id: account.id,
        device_name,
        app_version,
    };
    let session = session::open(&mut tx, new_session).await?;
    tx.commit().await?;
    Ok(Json(SessionResponse { session, account }))
}

fn bounded<'a>(value: &'a str, field: &str, max_chars: usize) -> Result<&'a str, AuthError> {
    let value = value.trim();
    if value.is_empty() || value.chars().count() > max_chars {
        return Err(AuthError::InvalidRequest(format!(
            "{field} must be 1 to {max_chars} characters"
        )));
    }
    Ok(value)
}

#[derive(Serialize)]
struct Me {
    #[serde(flatten)]
    account: Account,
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
    let access = Access::of(&account.plan, account.trial_ends_at);
    let usage = quota::summary(access, &today, &state.quotas, now);
    Ok(Json(Me { account, usage }))
}

async fn sign_out(State(state): State<AuthState>, signed_in: SignedIn) -> Result<StatusCode, AuthError> {
    session::close(&state.pool, &signed_in.token).await?;
    Ok(StatusCode::NO_CONTENT)
}

async fn delete_me(State(state): State<AuthState>, signed_in: SignedIn) -> Result<StatusCode, AuthError> {
    account::delete(&state.pool, signed_in.account_id).await?;
    Ok(StatusCode::NO_CONTENT)
}
