//! Opaque sessions: a random token given to the app, its SHA-256 in the database.
//! Signing out deletes the row; nothing else is revoked.

use axum::extract::FromRequestParts;
use axum::http::header::AUTHORIZATION;
use axum::http::request::Parts;
use sqlx::{PgConnection, PgPool};
use uuid::Uuid;

use super::AuthState;
use super::error::AuthError;
use super::secret;

pub struct NewSession<'a> {
    pub account_id: Uuid,
    pub device_name: &'a str,
    pub app_version: &'a str,
}

/// Returns the token to hand to the app; it is never stored.
pub async fn open(conn: &mut PgConnection, session: NewSession<'_>) -> Result<String, sqlx::Error> {
    let token = secret::random_token();
    sqlx::query!(
        "INSERT INTO sessions (account_id, token_hash, device_name, app_version) VALUES ($1, $2, $3, $4)",
        session.account_id,
        secret::digest(&token),
        session.device_name,
        session.app_version
    )
    .execute(conn)
    .await?;
    Ok(token)
}

pub async fn close(pool: &PgPool, token: &str) -> Result<(), sqlx::Error> {
    sqlx::query!("DELETE FROM sessions WHERE token_hash = $1", secret::digest(token))
        .execute(pool)
        .await?;
    Ok(())
}

/// A request carrying a live session (`Authorization: Bearer …`); otherwise `signed_out`.
pub struct SignedIn {
    pub account_id: Uuid,
    pub token: String,
}

impl FromRequestParts<AuthState> for SignedIn {
    type Rejection = AuthError;

    async fn from_request_parts(parts: &mut Parts, state: &AuthState) -> Result<Self, Self::Rejection> {
        let token = parts
            .headers
            .get(AUTHORIZATION)
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.strip_prefix("Bearer "))
            .filter(|token| secret::is_token(token))
            .ok_or(AuthError::SignedOut)?
            .to_owned();
        let account_id = sqlx::query_scalar!(
            "UPDATE sessions SET last_seen_at = now() WHERE token_hash = $1 RETURNING account_id",
            secret::digest(&token)
        )
        .fetch_optional(&state.pool)
        .await?
        .ok_or(AuthError::SignedOut)?;
        Ok(Self { account_id, token })
    }
}
