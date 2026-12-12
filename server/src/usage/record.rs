//! One `usage_events` row per relayed call. Never a text, a prompt or an audio: the table has no column for them.

use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Dictation,
    MeetingMic,
    MeetingSystem,
    Messages,
}

impl Kind {
    fn as_str(self) -> &'static str {
        match self {
            Self::Dictation => "dictation",
            Self::MeetingMic => "meeting_mic",
            Self::MeetingSystem => "meeting_system",
            Self::Messages => "messages",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Status {
    Ok,
    InvalidRequest,
    UpstreamUnavailable,
}

impl Status {
    fn as_str(self) -> &'static str {
        match self {
            Self::Ok => "ok",
            Self::InvalidRequest => "invalid_request",
            Self::UpstreamUnavailable => "upstream_unavailable",
        }
    }
}

/// A transcription token handed out (or refused). Its id is the `token_id` the app reports against.
pub async fn transcription_token(
    pool: &PgPool,
    account_id: Uuid,
    kind: Kind,
    seconds_allowed: i32,
    status: Status,
) -> Result<Uuid, sqlx::Error> {
    sqlx::query_scalar!(
        "INSERT INTO usage_events (account_id, kind, seconds_allowed, status) VALUES ($1, $2, $3, $4) RETURNING id",
        account_id,
        kind.as_str(),
        seconds_allowed,
        status.as_str()
    )
    .fetch_one(pool)
    .await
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
        Kind::Messages.as_str(),
        usage.model,
        usage.input_tokens,
        usage.output_tokens,
        usage.status.as_str()
    )
    .execute(pool)
    .await?;
    Ok(())
}
