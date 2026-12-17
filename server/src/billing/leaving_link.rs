//! The `leaving_links` table: a link to leave without the app, for an hour. It names the account to one page and to the
//! one thing done there, and opens nothing else: no session, no reading of anything.

use sqlx::{PgExecutor, PgPool};
use uuid::Uuid;

use crate::auth::secret;

const MINUTES: i32 = 60;

/// Its secret, of which only the hash is stored.
pub async fn make(pool: &PgPool, account_id: Uuid) -> Result<String, sqlx::Error> {
    let token = secret::random_token();
    sqlx::query!(
        "INSERT INTO leaving_links (token_hash, account_id, expires_at)
         VALUES ($1, $2, now() + make_interval(mins => $3))",
        secret::digest(&token),
        account_id,
        MINUTES
    )
    .execute(pool)
    .await?;
    Ok(token)
}

/// Whose it is, while nothing was done with it.
pub async fn read(executor: impl PgExecutor<'_>, token: &str) -> Result<Option<Uuid>, sqlx::Error> {
    sqlx::query_scalar!(
        "SELECT account_id FROM leaving_links WHERE token_hash = $1 AND expires_at > now() AND used_for IS NULL",
        secret::digest(token)
    )
    .fetch_optional(executor)
    .await
}

/// Taken for one action before it begins. The same one again finds it: a button pressed twice does one thing, and says it
/// twice.
pub async fn take(executor: impl PgExecutor<'_>, token: &str, action: &str) -> Result<Option<Uuid>, sqlx::Error> {
    sqlx::query_scalar!(
        "UPDATE leaving_links SET used_for = $2
         WHERE token_hash = $1 AND expires_at > now() AND (used_for IS NULL OR used_for = $2) RETURNING account_id",
        secret::digest(token),
        action
    )
    .fetch_optional(executor)
    .await
}

/// Nothing was done: the same link may try again, or do something else.
pub async fn give_back(executor: impl PgExecutor<'_>, token: &str) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE leaving_links SET used_for = NULL WHERE token_hash = $1",
        secret::digest(token)
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// Daily.
pub async fn purge_expired(executor: impl PgExecutor<'_>) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!("DELETE FROM leaving_links WHERE expires_at < now()")
        .execute(executor)
        .await?;
    Ok(deleted.rows_affected())
}
