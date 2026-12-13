//! Accounts: created on the first successful sign-in, deleted on request (RGPD).

use serde::Serialize;
use sqlx::{PgConnection, PgExecutor, PgPool};
use time::OffsetDateTime;
use uuid::Uuid;

#[derive(Debug, Serialize)]
pub struct Account {
    #[serde(skip)]
    pub id: Uuid,
    pub email: String,
    #[serde(with = "time::serde::rfc3339")]
    pub trial_ends_at: OffsetDateTime,
    /// Kept as text: an older build must still read a plan added later.
    pub plan: String,
}

/// Trimmed and lowercased; `None` when it cannot be an address.
pub fn normalize_email(raw: &str) -> Option<String> {
    let email = raw.trim().to_lowercase();
    let (local, domain) = email.split_once('@')?;
    let plausible = !local.is_empty()
        && domain.contains('.')
        && !domain.starts_with('.')
        && !domain.ends_with('.')
        && !domain.contains('@')
        && email.len() <= 254
        && !email.chars().any(|c| c.is_whitespace() || c.is_control());
    plausible.then_some(email)
}

/// The trial starts here, at the first successful sign-in (`trial_ends_at` is only shown for now).
pub async fn find_or_create(conn: &mut PgConnection, email: &str) -> Result<Account, sqlx::Error> {
    sqlx::query_as!(
        Account,
        "INSERT INTO accounts (email, trial_ends_at) VALUES ($1, now() + interval '15 days')
         ON CONFLICT (email) DO UPDATE SET email = EXCLUDED.email
         RETURNING id, email, trial_ends_at, plan",
        email
    )
    .fetch_one(conn)
    .await
}

pub async fn find(executor: impl PgExecutor<'_>, id: Uuid) -> Result<Option<Account>, sqlx::Error> {
    sqlx::query_as!(
        Account,
        "SELECT id, email, trial_ends_at, plan FROM accounts WHERE id = $1",
        id
    )
    .fetch_optional(executor)
    .await
}

/// The account, locked until the end of the transaction: two quota decisions for one account never overlap.
pub async fn find_for_update(conn: &mut PgConnection, id: Uuid) -> Result<Option<Account>, sqlx::Error> {
    sqlx::query_as!(
        Account,
        "SELECT id, email, trial_ends_at, plan FROM accounts WHERE id = $1 FOR UPDATE",
        id
    )
    .fetch_optional(conn)
    .await
}

/// Sessions go with the account (`ON DELETE CASCADE`); pending sign-in tokens for its address too.
pub async fn delete(pool: &PgPool, id: Uuid) -> Result<(), sqlx::Error> {
    let mut tx = pool.begin().await?;
    let email = sqlx::query_scalar!("DELETE FROM accounts WHERE id = $1 RETURNING email", id)
        .fetch_optional(&mut *tx)
        .await?;
    if let Some(email) = email {
        sqlx::query!("DELETE FROM login_tokens WHERE email = $1", email)
            .execute(&mut *tx)
            .await?;
    }
    tx.commit().await
}
