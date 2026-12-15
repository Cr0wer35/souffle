//! What people wrote, for the back office: with their address, to answer them, when there is one, and our answers.

use std::collections::HashMap;

use serde::Serialize;
use sqlx::PgPool;
use time::OffsetDateTime;
use uuid::Uuid;

use super::reply::Reply;
use crate::usage::access::{Access, Rights};

/// The newest. Twelve months of them may be more than a page should load.
const MOST: i64 = 500;

#[derive(Debug, Serialize)]
pub struct Inbox {
    /// All of those not settled, even past the ones listed.
    pub waiting: i64,
    pub feedback: Vec<Received>,
}

#[derive(Debug, Serialize)]
pub struct Received {
    pub id: Uuid,
    pub kind: String,
    /// As written: the page shows it as text.
    pub message: String,
    /// Of a reported dictation (`message` is then what should have been written), until it is settled.
    pub heard: Option<String>,
    pub written: Option<String>,
    pub app_version: String,
    pub os_version: String,
    /// The account's, or the one given to be answered without an account; None when none was given.
    pub email: Option<String>,
    /// As in `GET /v1/me`; None without an account.
    pub plan: Option<&'static str>,
    #[serde(with = "time::serde::rfc3339::option")]
    pub trial_ends_at: Option<OffsetDateTime>,
    #[serde(with = "time::serde::rfc3339")]
    pub created_at: OffsetDateTime,
    #[serde(with = "time::serde::rfc3339::option")]
    pub settled_at: Option<OffsetDateTime>,
    /// Our answers, the oldest first.
    pub replies: Vec<Reply>,
}

pub async fn read(pool: &PgPool, now: OffsetDateTime) -> Result<Inbox, sqlx::Error> {
    let waiting = sqlx::query_scalar!(r#"SELECT count(*) AS "count!" FROM feedback WHERE settled_at IS NULL"#)
        .fetch_one(pool)
        .await?;
    let rows = sqlx::query!(
        r#"SELECT f.id, f.kind, f.message, f.heard, f.written, f.app_version, f.os_version, f.created_at, f.settled_at,
                a.email AS "email?", a.trial_ends_at AS "trial_ends_at?", a.free_until,
                a.blocked_at, c.paid_until AS "paid_until?", c.lifetime_at AS "lifetime_at?"
         FROM feedback f LEFT JOIN accounts a ON a.id = f.account_id LEFT JOIN customers c ON c.account_id = a.id
         ORDER BY f.created_at DESC LIMIT $1"#,
        MOST
    )
    .fetch_all(pool)
    .await?;
    let ids: Vec<Uuid> = rows.iter().map(|row| row.id).collect();
    let mut replies = replies_of(pool, &ids).await?;
    let feedback = rows.into_iter().map(|row| {
        let rights = row.trial_ends_at.map(|trial_ends_at| Rights {
            blocked_at: row.blocked_at,
            free_until: row.free_until,
            trial_ends_at,
            // Only the name of the plan is shown, the same all week.
            free_week_started_at: None,
            paid_until: row.paid_until,
            lifetime_at: row.lifetime_at,
        });
        Received {
            id: row.id,
            kind: row.kind,
            message: row.message,
            heard: row.heard,
            written: row.written,
            app_version: row.app_version,
            os_version: row.os_version,
            email: row.email,
            plan: rights.map(|rights| Access::of(&rights, now).plan()),
            trial_ends_at: row.trial_ends_at,
            created_at: row.created_at,
            settled_at: row.settled_at,
            replies: replies.remove(&row.id).unwrap_or_default(),
        }
    });
    Ok(Inbox {
        waiting,
        feedback: feedback.collect(),
    })
}

/// In one query for the whole page.
async fn replies_of(pool: &PgPool, ids: &[Uuid]) -> Result<HashMap<Uuid, Vec<Reply>>, sqlx::Error> {
    let rows = sqlx::query!(
        "SELECT id, feedback_id, body, sent_at FROM feedback_replies WHERE feedback_id = ANY($1) ORDER BY sent_at, id",
        ids
    )
    .fetch_all(pool)
    .await?;
    let mut replies: HashMap<Uuid, Vec<Reply>> = HashMap::new();
    for row in rows {
        replies.entry(row.feedback_id).or_default().push(Reply {
            id: row.id,
            body: row.body,
            sent_at: row.sent_at,
        });
    }
    Ok(replies)
}
