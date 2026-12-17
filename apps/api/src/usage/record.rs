//! One `usage_events` row per relayed call. Never a text, a prompt or an audio: the table has no column for them.

use serde::Deserialize;
use sqlx::{PgConnection, PgPool};
use uuid::Uuid;

use super::budget::{self, Budget};
use super::price;

/// A transcription socket, as the app asks for it. Each one has its own allowance.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Stream {
    Dictation,
    MeetingMic,
    MeetingSystem,
}

impl Stream {
    const ALL: [Self; 3] = [Self::Dictation, Self::MeetingMic, Self::MeetingSystem];

    /// Also the `kind` of its rows; the messages relay writes `messages`.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Dictation => "dictation",
            Self::MeetingMic => "meeting_mic",
            Self::MeetingSystem => "meeting_system",
        }
    }

    fn of_kind(kind: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|stream| stream.as_str() == kind)
    }

    pub fn is_meeting(self) -> bool {
        self != Self::Dictation
    }
}

const MESSAGES_KIND: &str = "messages";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Status {
    Ok,
    /// A text call whose answer has not ended.
    Running,
    InvalidRequest,
    UpstreamUnavailable,
    AccountBlocked,
    DailyLimitReached,
    WeeklyLimitReached,
    FreeBudgetReached,
    RateLimited,
}

impl Status {
    fn as_str(self) -> &'static str {
        match self {
            Self::Ok => "ok",
            Self::Running => "running",
            Self::InvalidRequest => "invalid_request",
            Self::UpstreamUnavailable => "upstream_unavailable",
            Self::AccountBlocked => "account_blocked",
            Self::DailyLimitReached => "daily_limit_reached",
            Self::WeeklyLimitReached => "weekly_limit_reached",
            Self::FreeBudgetReached => "free_budget_reached",
            Self::RateLimited => "rate_limited",
        }
    }
}

/// A transcription token handed out, or refused with why.
pub enum TokenDecision {
    Granted { seconds: u32, budget: Option<Budget> },
    Refused(Status),
}

/// Written under the id the app chose: it reports against it even when the answer never reached it. `false` when that
/// id already names a row, left as is.
pub async fn transcription_token(
    conn: &mut PgConnection,
    id: Uuid,
    account_id: Uuid,
    stream: Stream,
    decision: TokenDecision,
) -> Result<bool, sqlx::Error> {
    let (seconds, budget, status) = match decision {
        TokenDecision::Granted { seconds, budget } => (Some(seconds), budget, Status::Ok),
        TokenDecision::Refused(status) => (None, None, status),
    };
    let cost = seconds.map_or(0, price::audio_microdollars);
    let unpaid = seconds.map_or(0, |seconds| budget::token_microdollars(stream, seconds, None));
    let inserted = sqlx::query!(
        "INSERT INTO usage_events
             (id, account_id, kind, seconds_allowed, cost_microdollars, unpaid_microdollars, budget, status)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
         ON CONFLICT (id) DO NOTHING",
        id,
        account_id,
        stream.as_str(),
        seconds.map(as_i32),
        as_i64(cost),
        as_i64(unpaid),
        budget.map(Budget::as_str),
        status.as_str()
    )
    .execute(conn)
    .await?;
    Ok(inserted.rows_affected() == 1)
}

/// A token reserved, then refused by the provider: it stops counting.
pub async fn token_not_minted(pool: &PgPool, token_id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE usage_events SET status = $2, cost_microdollars = 0, unpaid_microdollars = 0 WHERE id = $1",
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
    let mut tx = pool.begin().await?;
    let token = sqlx::query!(
        r#"SELECT kind, seconds_allowed AS "allowed!", seconds_reported FROM usage_events
           WHERE id = $1 AND account_id = $2 AND seconds_allowed IS NOT NULL AND status = 'ok' FOR UPDATE"#,
        token_id,
        account_id
    )
    .fetch_optional(&mut *tx)
    .await?;
    let Some((token, stream)) = token.and_then(|token| Stream::of_kind(&token.kind).map(|stream| (token, stream)))
    else {
        return Ok(Report::UnknownToken);
    };
    if token.seconds_reported.is_some() {
        return Ok(Report::Kept);
    }
    let allowed = u32::try_from(token.allowed).unwrap_or(0);
    // Arrondi à la seconde supérieure ; la conversion sature, puis le jeton plafonne.
    let reported = (seconds.ceil() as u32).min(allowed);
    sqlx::query!(
        "UPDATE usage_events SET seconds_reported = $2, cost_microdollars = $3, unpaid_microdollars = $4 WHERE id = $1",
        token_id,
        as_i32(reported),
        as_i64(price::audio_microdollars(reported)),
        as_i64(budget::token_microdollars(stream, allowed, Some(reported)))
    )
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(Report::Kept)
}

/// One call to `/v1/messages`. Its cost counts whatever its status: an answer that never came may still be billed.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct TextUsage {
    /// The model that answered, or the one asked for.
    pub model: Option<String>,
    /// All the prompt, cache included.
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cost_microdollars: u64,
    /// The provider never said how long the prompt was: the cost is a guess, and may be too low.
    pub is_a_guess: bool,
}

/// Written before the provider is called, at the most the call can take from its budget (`TextCall` ends it). A server
/// killed on the way leaves the row as it is: the budget keeps counting what may have been billed.
pub async fn text_started(
    conn: &mut PgConnection,
    account_id: Uuid,
    budget: Option<Budget>,
    model: &str,
    at_most_microdollars: u64,
) -> Result<Uuid, sqlx::Error> {
    sqlx::query_scalar!(
        "INSERT INTO usage_events (account_id, kind, model, unpaid_microdollars, budget, status)
         VALUES ($1, $2, $3, $4, $5, $6) RETURNING id",
        account_id,
        MESSAGES_KIND,
        model,
        as_i64(at_most_microdollars),
        budget.map(Budget::as_str),
        Status::Running.as_str()
    )
    .fetch_one(conn)
    .await
}

/// Its true cost replaces the most it could cost. A guess does not: the shared budget keeps that most, while the
/// account's own day takes the guess, so that a provider's outage does not use it up.
pub async fn text_ended(pool: &PgPool, id: Uuid, usage: &TextUsage, status: Status) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE usage_events SET model = $2, input_tokens = $3, output_tokens = $4, cost_microdollars = $5,
             unpaid_microdollars = CASE WHEN $7 THEN GREATEST(unpaid_microdollars, $5) ELSE $5 END, status = $6,
             duration_ms = EXTRACT(EPOCH FROM now() - at) * 1000
         WHERE id = $1",
        id,
        usage.model,
        usage.input_tokens.map(as_i32),
        usage.output_tokens.map(as_i32),
        as_i64(usage.cost_microdollars),
        status.as_str(),
        usage.is_a_guess
    )
    .execute(pool)
    .await?;
    Ok(())
}

/// A call that never left, and why.
pub async fn text_refused(
    conn: &mut PgConnection,
    account_id: Uuid,
    model: Option<&str>,
    status: Status,
) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "INSERT INTO usage_events (account_id, kind, model, status) VALUES ($1, $2, $3, $4)",
        account_id,
        MESSAGES_KIND,
        model,
        status.as_str()
    )
    .execute(conn)
    .await?;
    Ok(())
}

/// The calls of a deleted account lose its id after a week, the longest an allowance lasts: coming back before brings
/// nothing new. Returns how many did.
pub async fn forget_deleted_accounts(pool: &PgPool) -> Result<u64, sqlx::Error> {
    let forgotten = sqlx::query!(
        "UPDATE usage_events u SET account_id = NULL
         WHERE account_id IS NOT NULL AND at < now() - interval '7 days'
             AND NOT EXISTS (SELECT 1 FROM accounts a WHERE a.id = u.account_id)"
    )
    .execute(pool)
    .await?;
    Ok(forgotten.rows_affected())
}

fn as_i32(value: impl TryInto<i32>) -> i32 {
    value.try_into().unwrap_or(i32::MAX)
}

fn as_i64(value: u64) -> i64 {
    i64::try_from(value).unwrap_or(i64::MAX)
}
