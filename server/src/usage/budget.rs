//! The daily budgets shared by the accounts that do not pay: past its own, a group is refused until midnight in Paris,
//! whatever each account has left. They bound the bill when many accounts, or one that lies, spend at once. Anybody can
//! open a trial, so trials have their own budget: they never shut our testers out.
//!
//! The app says how long a socket lasted, and nothing here can check it. So a budget never counts a socket for less
//! than its floor: a meeting token in full, since a true meeting uses nearly all of it, and a dictation token for two
//! minutes, since a true one lasts seconds. A lying app can therefore spend at most five times what is counted
//! (600 s / 120 s), and only on dictation tokens.

use sqlx::PgConnection;
use time::OffsetDateTime;

use super::price;
use super::record::Stream;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Budget {
    Trials,
    Testers,
}

impl Budget {
    /// The `budget` of its rows.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Trials => "trials",
            Self::Testers => "testers",
        }
    }
}

/// The least a reported dictation counts.
pub const DICTATION_FLOOR_SECONDS: u32 = 120;

/// What a transcription token takes from the budget: all it allows until its seconds are reported, then no less than
/// its floor.
pub fn token_microdollars(stream: Stream, allowed: u32, reported: Option<u32>) -> u64 {
    let counted = match (stream, reported) {
        (Stream::Dictation, Some(seconds)) => seconds.max(DICTATION_FLOOR_SECONDS).min(allowed),
        _ => allowed,
    };
    price::audio_microdollars(counted)
}

/// Any number, the same for every decision.
const DECISIONS: i64 = 7_346_120_019;

/// Until the end of the transaction, nobody else decides: what a call takes is written before the next one reads.
/// Taken after the account's own lock, never before.
pub async fn one_decision_at_a_time(conn: &mut PgConnection) -> Result<(), sqlx::Error> {
    sqlx::query("SELECT pg_advisory_xact_lock($1)")
        .bind(DECISIONS)
        .execute(conn)
        .await?;
    Ok(())
}

/// Spent today, calls still running included: each counts for the most it can cost until it ends.
pub async fn spent_today(conn: &mut PgConnection, budget: Budget, now: OffsetDateTime) -> Result<u64, sqlx::Error> {
    let spent = sqlx::query_scalar!(
        r#"SELECT COALESCE(SUM(unpaid_microdollars), 0)::bigint AS "spent!" FROM usage_events
           WHERE unpaid_microdollars > 0 AND budget = $1 AND at >= date_trunc('day', $2::timestamptz, 'Europe/Paris')"#,
        budget.as_str(),
        now
    )
    .fetch_one(conn)
    .await?;
    Ok(u64::try_from(spent).unwrap_or(0))
}
