//! Invitations: a personal link an admin makes for a friend, one use. The friend gives the address he will sign in with
//! (`invitation_form`); at the first sign-in with it, or at once if the account exists, `free_until` moves three months
//! ahead. Only the code's digest is kept, and the mailbox only as a keyed hash, until the invitation is used or expires.

use serde::Serialize;
use sqlx::PgPool;
use time::OffsetDateTime;
use uuid::Uuid;

use super::address::Address;
use super::secret;
use super::trial_history::HistoryKey;

/// To accept it, from the day it is made.
const DAYS_TO_ACCEPT: i32 = 30;
/// To sign in, from the first time an address was given.
const DAYS_TO_SIGN_IN: i32 = 30;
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
    Ok(accepted.rows_affected() == 1)
}

fn hash(key: &HistoryKey, mailbox: &str) -> Vec<u8> {
    key.keyed(PREFIX, mailbox.as_bytes())
}
