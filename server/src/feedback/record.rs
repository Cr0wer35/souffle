//! The `feedback` table: the text stays there and in no log.

use serde::Deserialize;
use sqlx::PgPool;
use uuid::Uuid;

pub const PER_DAY: i64 = 10;
/// Written in the privacy notice.
const KEPT_MONTHS: i32 = 12;

#[derive(Debug, Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Bug,
    Idea,
    Love,
}

impl Kind {
    fn as_str(self) -> &'static str {
        match self {
            Self::Bug => "bug",
            Self::Idea => "idea",
            Self::Love => "love",
        }
    }
}

pub struct Feedback<'a> {
    pub account_id: Uuid,
    pub kind: Kind,
    pub message: &'a str,
    pub app_version: &'a str,
    pub os_version: &'a str,
}

/// False when this person already sent ten in 24 hours.
pub async fn add(pool: &PgPool, feedback: Feedback<'_>) -> Result<bool, sqlx::Error> {
    let mut tx = pool.begin().await?;
    // Le compte est verrouillé : plusieurs envois à la fois sont comptés l'un après l'autre.
    sqlx::query!("SELECT id FROM accounts WHERE id = $1 FOR UPDATE", feedback.account_id)
        .fetch_one(&mut *tx)
        .await?;
    let today = sqlx::query_scalar!(
        r#"SELECT count(*) AS "count!" FROM feedback WHERE account_id = $1 AND created_at > now() - interval '1 day'"#,
        feedback.account_id
    )
    .fetch_one(&mut *tx)
    .await?;
    if today >= PER_DAY {
        return Ok(false);
    }
    sqlx::query!(
        "INSERT INTO feedback (account_id, kind, message, app_version, os_version) VALUES ($1, $2, $3, $4, $5)",
        feedback.account_id,
        feedback.kind.as_str(),
        feedback.message,
        feedback.app_version,
        feedback.os_version
    )
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(true)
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
