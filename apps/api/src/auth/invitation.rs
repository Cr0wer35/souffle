//! Invitations: a personal link an admin makes for a friend, one use. The friend gives the address he will sign in with
//! (`invitation_form`); at the first sign-in with it, or at once if the account exists, `free_until` moves three months
//! ahead. Only the code's digest is kept, and the mailbox only as a keyed hash, until the invitation is used or expires.

use serde::Serialize;
use sqlx::{PgConnection, PgPool};
use time::OffsetDateTime;
use uuid::Uuid;

use super::account;
use super::address::Address;
use super::secret;
use super::trial_history::HistoryKey;

/// To accept it, from the day it is made.
const DAYS_TO_ACCEPT: i32 = 30;
/// To sign in, from the first time an address was given.
const DAYS_TO_SIGN_IN: i32 = 30;
/// Given from the day it is used, unless the account already has more.
const MONTHS_GIVEN: i32 = 3;
/// The line it leaves in `admin_actions`, under the name of the admin who made it.
const ACTION: &str = "invitation";
const REASON: &str = "trois mois offerts";
/// Of its mailbox hashes: one table's hashes tell nothing about another's.
const PREFIX: &str = "invitation:";
/// A first name, for the admin.
pub const FOR_WHOM_MAX_CHARS: usize = 100;

/// The page of the site the friend opens. The code is after `#`: no server sees it in an address.
pub fn link(site_url: &str, code: &str) -> String {
    format!("{site_url}/invitation#{code}")
}

/// The code is shown once, to the admin who made it; only its digest is kept.
pub struct Made {
    pub code: String,
    pub expires_at: OffsetDateTime,
}

pub async fn make(pool: &PgPool, for_whom: &str, made_by: &str) -> Result<Made, sqlx::Error> {
    let code = secret::random_token();
    let expires_at = sqlx::query_scalar!(
        "INSERT INTO invitations (code_hash, for_whom, made_by, expires_at)
         VALUES ($1, $2, $3, now() + make_interval(days => $4)) RETURNING expires_at",
        secret::digest(&code),
        for_whom,
        made_by,
        DAYS_TO_ACCEPT
    )
    .fetch_one(pool)
    .await?;
    Ok(Made { code, expires_at })
}

/// What the back office shows of one. Never an address: there is none to show.
#[derive(Debug, Serialize)]
pub struct Invitation {
    pub id: Uuid,
    pub for_whom: String,
    #[serde(with = "time::serde::rfc3339")]
    pub created_at: OffsetDateTime,
    /// To accept it, or once accepted, to sign in.
    #[serde(with = "time::serde::rfc3339")]
    pub expires_at: OffsetDateTime,
    #[serde(with = "time::serde::rfc3339::option")]
    pub accepted_at: Option<OffsetDateTime>,
    #[serde(with = "time::serde::rfc3339::option")]
    pub used_at: Option<OffsetDateTime>,
}

/// The latest first.
pub async fn list(pool: &PgPool) -> Result<Vec<Invitation>, sqlx::Error> {
    sqlx::query_as!(
        Invitation,
        "SELECT id, for_whom, created_at, expires_at, accepted_at, used_at FROM invitations ORDER BY created_at DESC"
    )
    .fetch_all(pool)
    .await
}

/// The address the friend will sign in with, given on the site; another one may replace it until it is used. False when
/// the code is unknown, used or expired.
pub async fn accept(pool: &PgPool, key: &HistoryKey, code: &str, address: &Address) -> Result<bool, sqlx::Error> {
    // Le délai pour se connecter part de la première adresse donnée : en donner une autre ne le prolonge pas.
    let accepted = sqlx::query!(
        "UPDATE invitations SET mailbox_hash = $2, accepted_at = COALESCE(accepted_at, now()),
             expires_at = CASE WHEN accepted_at IS NULL THEN now() + make_interval(days => $3) ELSE expires_at END
         WHERE code_hash = $1 AND used_at IS NULL AND expires_at > now()",
        secret::digest(code),
        hash(key, &address.mailbox),
        DAYS_TO_SIGN_IN
    )
    .execute(pool)
    .await?;
    if accepted.rows_affected() == 0 {
        return Ok(false);
    }
    // Revu une fois l'adresse enregistrée : un compte fait entre-temps, ou depuis longtemps, l'a tout de suite.
    if let Some(account) = account::find_by_mailbox(pool, &address.mailbox).await? {
        apply(&mut *pool.acquire().await?, key, account.id, &account.mailbox).await?;
    }
    Ok(true)
}

/// In one statement: the waiting invitation of that mailbox is used, `free_until` moves three months from now unless it
/// is later already, and the admin who made it signs a line in `admin_actions`. Two at once apply it once: the second
/// finds it used. The new `free_until` when one was applied.
pub async fn apply(
    conn: &mut PgConnection,
    key: &HistoryKey,
    account_id: Uuid,
    mailbox: &str,
) -> Result<Option<OffsetDateTime>, sqlx::Error> {
    sqlx::query_scalar!(
        r#"WITH used AS (
               UPDATE invitations SET used_at = now(), account_id = $1, mailbox_hash = NULL
               WHERE mailbox_hash = $2 AND used_at IS NULL AND expires_at > now()
               RETURNING made_by
           ), given AS (
               UPDATE accounts SET free_until = greatest(free_until, now() + make_interval(months => $3))
               WHERE id = $1 AND EXISTS (SELECT FROM used)
               RETURNING free_until
           ), noted AS (
               INSERT INTO admin_actions (account_id, action, reason, done_by)
               SELECT $1, $4, $5, made_by FROM used
           )
           SELECT free_until AS "free_until!" FROM given"#,
        account_id,
        hash(key, mailbox),
        MONTHS_GIVEN,
        ACTION,
        REASON
    )
    .fetch_optional(conn)
    .await
}

fn hash(key: &HistoryKey, mailbox: &str) -> Vec<u8> {
    key.keyed(PREFIX, mailbox.as_bytes())
}

/// After a sign-in is recorded: an address given while its account was being made is seen only now.
/// Nothing is lost when it fails: the invitation still waits for the next sign-in.
pub async fn apply_once_recorded(pool: &PgPool, key: &HistoryKey, account_id: Uuid, mailbox: &str) {
    let applied = async { apply(&mut *pool.acquire().await?, key, account_id, mailbox).await };
    if let Err(error) = applied.await {
        tracing::error!(%error, "a waiting invitation was not looked for after a sign-in");
    }
}
