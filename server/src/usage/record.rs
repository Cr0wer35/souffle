//! One `usage_events` row per relayed call. Never a text, a prompt or an audio: the table has no column for them.

use serde::Deserialize;
use sqlx::{PgConnection, PgPool};
use uuid::Uuid;

/// A transcription socket, as the app asks for it. Each one has its own daily allowance.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Stream {
    Dictation,
    MeetingMic,
    MeetingSystem,
}

impl Stream {
    /// Also the `kind` of its rows; the messages relay writes `messages`.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Dictation => "dictation",
            Self::MeetingMic => "meeting_mic",
            Self::MeetingSystem => "meeting_system",
        }
    }
}

const MESSAGES_KIND: &str = "messages";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Status {
    Ok,
    InvalidRequest,
    UpstreamUnavailable,
    TrialOver,
    DailyLimitReached,
    RateLimited,
}

impl Status {
    fn as_str(self) -> &'static str {
        match self {
            Self::Ok => "ok",
            Self::InvalidRequest => "invalid_request",
            Self::UpstreamUnavailable => "upstream_unavailable",
            Self::TrialOver => "trial_over",
            Self::DailyLimitReached => "daily_limit_reached",
            Self::RateLimited => "rate_limited",
        }
    }
}

/// A transcription token handed out (or refused, then without `seconds_allowed`), under the id the app chose: it
/// reports against it even when the answer never reached it. `false` when that id already names a row, left as is.
pub async fn transcription_token(
    conn: &mut PgConnection,
    id: Uuid,
    account_id: Uuid,
    stream: Stream,
    seconds_allowed: Option<i32>,
    status: Status,
) -> Result<bool, sqlx::Error> {
    let inserted = sqlx::query!(
        "INSERT INTO usage_events (id, account_id, kind, seconds_allowed, status) VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT (id) DO NOTHING",
        id,
        account_id,
        stream.as_str(),
        seconds_allowed,
        status.as_str()
    )
    .execute(conn)
    .await?;
    Ok(inserted.rows_affected() == 1)
}

/// A token reserved, then refused by the provider: it stops counting.
pub async fn token_not_minted(pool: &PgPool, token_id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE usage_events SET status = $2 WHERE id = $1",
        token_id,
        Status::UpstreamUnavailable.as_str()
    )
    .execute(pool)
    .await?;
    Ok(())
}

/// `Kept` also when an earlier report already counted: the first one wins, the app need not care.
pub enum Report {
    Kept,
    UnknownToken,
}

/// The app's count after the socket closed, capped by what the token allowed. The first report wins.
pub async fn report_seconds(
    pool: &PgPool,
    account_id: Uuid,
    token_id: Uuid,
    seconds: f64,
) -> Result<Report, sqlx::Error> {
    // Arrondi à la seconde supérieure, puis plafonné : la valeur reste un entier, jamais au-delà du jeton.
    let seconds = seconds.ceil().min(f64::from(i32::MAX)) as i32;
    let known = sqlx::query_scalar!(
        r#"WITH token AS (
               SELECT id, seconds_reported FROM usage_events
               WHERE id = $1 AND account_id = $2 AND kind <> 'messages' AND status = 'ok'
           ), kept AS (
               UPDATE usage_events SET seconds_reported = LEAST($3, seconds_allowed)
               WHERE id = (SELECT id FROM token WHERE seconds_reported IS NULL)
               RETURNING id
           )
           SELECT EXISTS (SELECT 1 FROM token) AS "known!""#,
        token_id,
        account_id,
        seconds
    )
    .fetch_one(pool)
    .await?;
    Ok(if known { Report::Kept } else { Report::UnknownToken })
}

pub struct MessagesUsage<'a> {
    pub model: Option<&'a str>,
    pub input_tokens: Option<i32>,
    pub output_tokens: Option<i32>,
    pub status: Status,
}

pub async fn messages(pool: &PgPool, account_id: Uuid, usage: MessagesUsage<'_>) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "INSERT INTO usage_events (account_id, kind, model, input_tokens, output_tokens, status)
         VALUES ($1, $2, $3, $4, $5, $6)",
        account_id,
        MESSAGES_KIND,
        usage.model,
        usage.input_tokens,
        usage.output_tokens,
        usage.status.as_str()
    )
    .execute(pool)
    .await?;
    Ok(())
}
