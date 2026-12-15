//! Opaque sessions: a random token given to the app, its SHA-256 in the database.
//! Signing out deletes the row; nothing else is revoked.

use axum::extract::{FromRef, FromRequestParts, OptionalFromRequestParts};
use axum::http::header::AUTHORIZATION;
use axum::http::request::Parts;
use sqlx::{PgConnection, PgPool};
use uuid::Uuid;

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

/// The app's version, on every `/v1` request (`http::version` refuses those too old).
pub const VERSION_HEADER: &str = "x-souffle-version";
/// As at sign-in (`routes`).
const MAX_VERSION_LENGTH: usize = 32;

/// A session ends after 90 days without use; each use pushes the end back.
pub const IDLE_LIFETIME_DAYS: i32 = 90;

/// The account of a live session, or `None` (unknown, signed out, or unused for 90 days).
/// `last_seen_at` is written at most once an hour, the version when it changes: most requests only read.
pub async fn account_for(pool: &PgPool, token: &str, version: Option<&str>) -> Result<Option<Uuid>, sqlx::Error> {
    let live = sqlx::query!(
        r#"SELECT id, account_id, last_seen_at < now() - interval '1 hour' AS "stale!",
                  app_version <> COALESCE($3, app_version) AS "updated!"
           FROM sessions WHERE token_hash = $1 AND last_seen_at > now() - make_interval(days => $2)"#,
        secret::digest(token),
        IDLE_LIFETIME_DAYS,
        version
    )
    .fetch_optional(pool)
    .await?;
    let Some(live) = live else { return Ok(None) };
    if live.stale || live.updated {
        sqlx::query!(
            "UPDATE sessions SET last_seen_at = now(), app_version = COALESCE($2, app_version) WHERE id = $1",
            live.id,
            version
        )
        .execute(pool)
        .await?;
    }
    Ok(Some(live.account_id))
}

/// A request carrying a live session (`Authorization: Bearer …`); otherwise `signed_out`.
pub struct SignedIn {
    pub account_id: Uuid,
    pub token: String,
}

/// No `Authorization` header: nobody is signed in. A header that is wrong is refused, never taken for nobody.
impl<S> OptionalFromRequestParts<S> for SignedIn
where
    PgPool: FromRef<S>,
    S: Send + Sync,
{
    type Rejection = AuthError;

    async fn from_request_parts(parts: &mut Parts, state: &S) -> Result<Option<Self>, Self::Rejection> {
        if !parts.headers.contains_key(AUTHORIZATION) {
            return Ok(None);
        }
        <Self as FromRequestParts<S>>::from_request_parts(parts, state)
            .await
            .map(Some)
    }
}

impl<S> FromRequestParts<S> for SignedIn
where
    PgPool: FromRef<S>,
    S: Send + Sync,
{
    type Rejection = AuthError;

    async fn from_request_parts(parts: &mut Parts, state: &S) -> Result<Self, Self::Rejection> {
        let token = parts
            .headers
            .get(AUTHORIZATION)
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.strip_prefix("Bearer "))
            .filter(|token| secret::is_token(token))
            .ok_or(AuthError::SignedOut)?
            .to_owned();
        let version = parts.headers.get(VERSION_HEADER).and_then(|value| value.to_str().ok());
        let version = version.filter(|version| version.len() <= MAX_VERSION_LENGTH);
        let account_id = account_for(&PgPool::from_ref(state), &token, version)
            .await?
            .ok_or(AuthError::SignedOut)?;
        // Le journal de la requête porte l'id du compte, jamais l'e-mail.
        tracing::Span::current().record("account_id", tracing::field::display(account_id));
        Ok(Self { account_id, token })
    }
}
