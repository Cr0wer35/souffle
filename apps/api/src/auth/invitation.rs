//! Invitations: a personal link an admin makes for a friend, one use. The friend gives the address he will sign in with
//! (`invitation_form`); at the first sign-in with it, or at once if the account exists, `free_until` moves three months
//! ahead. Only the code's digest is kept, and the mailbox only as a keyed hash, until the invitation is used or expires.

use serde::Serialize;
use sqlx::{PgConnection, PgPool};
use time::{Date, OffsetDateTime};
use uuid::Uuid;

use super::AuthState;
use super::account;
use super::address::Address;
use super::secret;
use super::trial_history::HistoryKey;
use crate::email::invitation::end_email;

/// To accept it, from the day it is made.
const DAYS_TO_ACCEPT: i32 = 30;
/// To sign in, from the first time an address was given.
const DAYS_TO_SIGN_IN: i32 = 30;
/// Given from the day it is used, unless the account already has more.
const MONTHS_GIVEN: i32 = 3;
/// The line it leaves in `admin_actions`, under the name of the admin who made it.
const ACTION: &str = "invitation";
const REASON: &str = "trois mois offerts";
/// The word before the end of what it gave, so many days ahead.
const DAYS_BEFORE_THE_END: i32 = 7;
/// Written in the privacy notice: after use or expiry. One day less here, for a purge once a day.
const KEPT_MONTHS: i32 = 12;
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
    // Une seule invitation attend une boîte : une autre qui l'attendait déjà s'arrête là, sinon une connexion les
    // utiliserait toutes (une ligne et un mot de fin chacune).
    let accepted = sqlx::query_scalar!(
        r#"WITH this AS (
               UPDATE invitations SET mailbox_hash = $2, accepted_at = COALESCE(accepted_at, now()),
                   expires_at = CASE WHEN accepted_at IS NULL THEN now() + make_interval(days => $3) ELSE expires_at END
               WHERE code_hash = $1 AND used_at IS NULL AND expires_at > now()
               RETURNING id
           ), others AS (
               UPDATE invitations SET mailbox_hash = NULL, expires_at = least(expires_at, now())
               WHERE mailbox_hash = $2 AND used_at IS NULL AND id NOT IN (SELECT id FROM this)
                 AND EXISTS (SELECT FROM this)
           )
           SELECT count(*) AS "accepted!" FROM this"#,
        secret::digest(code),
        hash(key, &address.mailbox),
        DAYS_TO_SIGN_IN
    )
    .fetch_one(pool)
    .await?;
    if accepted == 0 {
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
    key.mac(format!("{PREFIX}{mailbox}").as_bytes()).to_vec()
}

/// After a sign-in is recorded: an address given while its account was being made is seen only now.
/// When it fails, the invitation still waits until it expires: the friend gets it by giving the address again on the page.
pub async fn apply_once_recorded(pool: &PgPool, key: &HistoryKey, account_id: Uuid, mailbox: &str) {
    let applied = async { apply(&mut *pool.acquire().await?, key, account_id, mailbox).await };
    if let Err(error) = applied.await {
        tracing::error!(%error, "a waiting invitation was not looked for after a sign-in");
    }
}

/// Every night: the word a week before the end of what an invitation gave, then what is no longer kept.
pub async fn every_night(state: &AuthState) {
    match ending(&state.pool).await {
        Ok(ending) => {
            for end in ending {
                if let Err(error) = warn(state, &end).await {
                    tracing::error!(invitation = %end.id, %error, "the end of an invitation was not told: tried again tomorrow");
                }
            }
        }
        Err(error) => tracing::error!(%error, "the ends of invitations were not read"),
    }
    match forget(&state.pool).await {
        Ok((addresses, rows)) => tracing::info!(addresses, rows, "expired invitations forgotten"),
        Err(error) => tracing::error!(%error, "expired invitations not forgotten"),
    }
}

/// The end of the access an invitation gave, still as it gave it.
struct Ending {
    id: Uuid,
    email: String,
    ends_at: OffsetDateTime,
    /// In Paris.
    ends_on: Date,
    warned_for: Option<OffsetDateTime>,
}

/// Only what the invitation gave: `free_until` still three months after its use (one statement wrote both), so neither a
/// longer one it left as it was nor one the support moved since. Not who pays, nor who is blocked.
async fn ending(pool: &PgPool) -> Result<Vec<Ending>, sqlx::Error> {
    sqlx::query_as!(
        Ending,
        r#"SELECT i.id, a.email, a.free_until AS "ends_at!",
                  (a.free_until AT TIME ZONE 'Europe/Paris')::date AS "ends_on!", i.end_warned_for AS warned_for
           FROM invitations i JOIN accounts a ON a.id = i.account_id
           WHERE a.free_until = i.used_at + make_interval(months => $1)
             AND a.free_until > now() AND a.free_until <= now() + make_interval(days => $2)
             AND a.blocked_at IS NULL AND i.end_warned_for IS DISTINCT FROM a.free_until
             AND NOT EXISTS (SELECT FROM customers c WHERE c.account_id = a.id
                             AND (c.lifetime_at IS NOT NULL OR c.paid_until > now()))"#,
        MONTHS_GIVEN,
        DAYS_BEFORE_THE_END
    )
    .fetch_all(pool)
    .await
}

/// Once per end: taken before it leaves, given back when it did not. Not a word the law wants: one of the day's e-mails,
/// or tomorrow.
async fn warn(state: &AuthState, end: &Ending) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    if state.limits.mail().is_err() {
        return Ok(());
    }
    // Pris seulement si la fin lue est toujours la bonne : prolongé, payé ou bloqué entre-temps, rien ne part.
    let taken = sqlx::query!(
        "UPDATE invitations i SET end_warned_for = $2 FROM accounts a
         WHERE i.id = $1 AND i.end_warned_for IS NOT DISTINCT FROM $3 AND a.id = i.account_id
           AND a.free_until = $2 AND a.blocked_at IS NULL
           AND NOT EXISTS (SELECT FROM customers c WHERE c.account_id = a.id
                           AND (c.lifetime_at IS NOT NULL OR c.paid_until > now()))",
        end.id,
        end.ends_at,
        end.warned_for
    )
    .execute(&state.pool)
    .await?;
    if taken.rows_affected() == 0 {
        return Ok(());
    }
    let sent = state
        .mailer
        .send(&end_email(&end.email, end.ends_on, &state.site_url))
        .await;
    if sent.is_err() {
        sqlx::query!(
            "UPDATE invitations SET end_warned_for = $2 WHERE id = $1",
            end.id,
            end.warned_for
        )
        .execute(&state.pool)
        .await?;
    }
    Ok(sent?)
}

/// The addresses of the expired ones, then the rows twelve months after use or expiry. How many of each went.
async fn forget(pool: &PgPool) -> Result<(u64, u64), sqlx::Error> {
    let addresses = sqlx::query!(
        "UPDATE invitations SET mailbox_hash = NULL WHERE mailbox_hash IS NOT NULL AND expires_at <= now()"
    )
    .execute(pool)
    .await?;
    let rows = sqlx::query!(
        "DELETE FROM invitations
         WHERE COALESCE(used_at, expires_at) < now() - make_interval(months => $1) + interval '1 day'",
        KEPT_MONTHS
    )
    .execute(pool)
    .await?;
    Ok((addresses.rows_affected(), rows.rows_affected()))
}
