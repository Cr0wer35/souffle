//! The session of the back office in a browser: a cookie for its host alone, out of reach of scripts, 12 hours. Its
//! token is worth nothing anywhere else, and a session of the app is worth nothing here.

use axum::extract::{FromRequestParts, Request, State};
use axum::http::header::{CACHE_CONTROL, COOKIE, ORIGIN};
use axum::http::request::Parts;
use axum::http::{HeaderMap, HeaderValue};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};
use sqlx::PgPool;

use super::AdminState;
use super::error::AdminError;
use crate::auth::error::AuthError;
use crate::auth::secret;

/// `__Host-`: the browser refuses it without `Secure`, with a `Domain`, or from another host.
const NAME: &str = "__Host-souffle_admin";
const HOURS: i32 = 12;

/// Returns the `Set-Cookie` that opens the back office.
pub async fn open(pool: &PgPool, mailbox: &str) -> Result<String, sqlx::Error> {
    let token = secret::random_token();
    sqlx::query!(
        "INSERT INTO admin_sessions (token_hash, mailbox, expires_at) VALUES ($1, $2, now() + make_interval(hours => $3))",
        secret::digest(&token),
        mailbox,
        HOURS
    )
    .execute(pool)
    .await?;
    Ok(set_cookie(&token, HOURS * 3600))
}

/// Returns the `Set-Cookie` that takes the cookie away.
pub async fn close(pool: &PgPool, token: &str) -> Result<String, sqlx::Error> {
    sqlx::query!(
        "DELETE FROM admin_sessions WHERE token_hash = $1",
        secret::digest(token)
    )
    .execute(pool)
    .await?;
    Ok(set_cookie("", 0))
}

pub async fn forget_expired(pool: &PgPool) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!("DELETE FROM admin_sessions WHERE expires_at <= now()")
        .execute(pool)
        .await?;
    Ok(deleted.rows_affected())
}

fn set_cookie(token: &str, seconds: i32) -> String {
    format!("{NAME}={token}; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age={seconds}")
}

/// A request from the back office, by someone still in `SOUFFLE_ADMIN_EMAILS`; otherwise `signed_out` or `forbidden`.
pub struct WebAdmin {
    pub token: String,
    /// Who it is, as `SOUFFLE_ADMIN_EMAILS` knows them.
    pub mailbox: String,
}

impl FromRequestParts<AdminState> for WebAdmin {
    type Rejection = AdminError;

    async fn from_request_parts(parts: &mut Parts, state: &AdminState) -> Result<Self, Self::Rejection> {
        let token = token(&parts.headers).ok_or(AuthError::SignedOut)?.to_owned();
        let mailbox = sqlx::query_scalar!(
            "SELECT mailbox FROM admin_sessions WHERE token_hash = $1 AND expires_at > now()",
            secret::digest(&token)
        )
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AuthError::SignedOut)?;
        if !state.admins.contains(&mailbox) {
            return Err(AdminError::Forbidden);
        }
        Ok(Self { token, mailbox })
    }
}

pub fn token(headers: &HeaderMap) -> Option<&str> {
    let cookies = headers.get_all(COOKIE).iter().filter_map(|value| value.to_str().ok());
    cookies
        .flat_map(|line| line.split(';'))
        .filter_map(|cookie| cookie.trim().split_once('='))
        .find_map(|(name, token)| (name == NAME && secret::is_token(token)).then_some(token))
}

/// On every admin route: what changes something comes from the page of the back office, and nothing is kept by the
/// browser. Without `SOUFFLE_ADMIN_URL` there is no such page, so nobody signs in.
pub async fn guard(State(state): State<AdminState>, request: Request, next: Next) -> Response {
    let reads = request.method().is_safe();
    let origin = request.headers().get(ORIGIN).and_then(|value| value.to_str().ok());
    if !reads && (origin.is_none() || origin != state.url.as_deref()) {
        return AdminError::Forbidden.into_response();
    }
    let mut response = next.run(request).await;
    response
        .headers_mut()
        .insert(CACHE_CONTROL, HeaderValue::from_static("no-store"));
    response
}
