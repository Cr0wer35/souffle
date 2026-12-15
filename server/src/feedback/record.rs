//! The `feedback` table: the text stays there and in no log.

use serde::Deserialize;
use sqlx::PgPool;
use uuid::Uuid;

pub const PER_DAY: i64 = 10;
/// Without an account, from one network: enough to write again after a typo, too few to fill the inbox.
pub const ANONYMOUS_PER_HOUR: u32 = 5;
/// Characters of each text of a reported dictation.
pub const DICTATION_MAX: usize = 20_000;
/// Written in the privacy notice, like the 30 days of a reported dictation: one less here, for a purge once a day.
const KEPT_MONTHS: i32 = 12;
const DICTATION_DAYS: i32 = 29;

#[derive(Debug, Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Bug,
    Idea,
    Love,
    /// « Cette dictée est fausse »: the only one that holds dictated text.
    Dictation,
}

impl Kind {
    fn as_str(self) -> &'static str {
        match self {
            Self::Bug => "bug",
            Self::Idea => "idea",
            Self::Love => "love",
            Self::Dictation => "dictation",
        }
    }
}

pub struct Feedback<'a> {
    /// None without an account.
    pub account_id: Option<Uuid>,
    /// Given without an account, to be answered.
    pub reply_to: Option<&'a str>,
    pub kind: Kind,
    /// For a dictation, what should have been written; may be empty.
    pub message: &'a str,
    pub dictation: Option<Dictation<'a>>,
    pub app_version: &'a str,
    pub os_version: &'a str,
}

pub struct Dictation<'a> {
    /// Missing when the Mac no longer has it.
    pub heard: Option<&'a str>,
    pub written: &'a str,
}

/// False when this person already sent ten in 24 hours. Without an account, the network is counted by the caller.
pub async fn add(pool: &PgPool, feedback: Feedback<'_>) -> Result<bool, sqlx::Error> {
    let mut tx = pool.begin().await?;
    if let Some(account_id) = feedback.account_id {
        // Le compte est verrouillé : plusieurs envois à la fois sont comptés l'un après l'autre.
        sqlx::query!("SELECT id FROM accounts WHERE id = $1 FOR UPDATE", account_id)
            .fetch_one(&mut *tx)
            .await?;
        let today = sqlx::query_scalar!(
            r#"SELECT count(*) AS "count!" FROM feedback WHERE account_id = $1 AND created_at > now() - interval '1 day'"#,
            account_id
        )
        .fetch_one(&mut *tx)
        .await?;
        if today >= PER_DAY {
            return Ok(false);
        }
    }
    sqlx::query!(
        "INSERT INTO feedback (account_id, reply_to, kind, message, heard, written, app_version, os_version)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
        feedback.account_id,
        feedback.reply_to,
        feedback.kind.as_str(),
        feedback.message,
        feedback.dictation.as_ref().and_then(|dictation| dictation.heard),
        feedback.dictation.as_ref().map(|dictation| dictation.written),
        feedback.app_version,
        feedback.os_version
    )
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(true)
}

/// False when there is no such feedback. Settled twice, the first time stays. The texts of a dictation go at once.
pub async fn settle(pool: &PgPool, id: Uuid) -> Result<bool, sqlx::Error> {
    let found = sqlx::query!(
        "UPDATE feedback SET settled_at = COALESCE(settled_at, now()), heard = NULL, written = NULL,
             message = CASE WHEN kind = 'dictation' THEN '' ELSE message END
         WHERE id = $1",
        id
    )
    .execute(pool)
    .await?;
    Ok(found.rows_affected() == 1)
}

/// The dictations nobody settled in time: their texts go, and with nothing left to read they count as settled.
pub async fn forget_dictations(pool: &PgPool) -> Result<u64, sqlx::Error> {
    let erased = sqlx::query!(
        "UPDATE feedback SET settled_at = now(), heard = NULL, written = NULL, message = ''
         WHERE kind = 'dictation' AND settled_at IS NULL AND created_at < now() - make_interval(days => $1)",
        DICTATION_DAYS
    )
    .execute(pool)
    .await?;
    Ok(erased.rows_affected())
}

pub async fn forget_old(pool: &PgPool) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!(
        "DELETE FROM feedback WHERE created_at < now() - make_interval(months => $1)",
        KEPT_MONTHS
    )
    .execute(pool)
    .await?;
    Ok(deleted.rows_affected())
}
