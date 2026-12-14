//! The daily budget shared by the accounts that do not pay: past it they are refused until midnight in Paris, whatever
//! each of them has left. It bounds the bill when many accounts, or one that lies, spend at once.
//!
//! The app says how long a socket lasted, and nothing here can check it. So the budget never counts a socket for less
//! than its floor: a meeting token in full, since a true meeting uses nearly all of it, and a dictation token for two
//! minutes, since a true one lasts seconds. A lying app can therefore spend at most five times what is counted
//! (600 s / 120 s), and only on dictation tokens.

use sqlx::PgConnection;
use time::OffsetDateTime;

use super::price;
use super::record::Stream;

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

/// Spent today by all the accounts that do not pay. Compared before each call and not reserved, like the text of an
/// account: calls decided at the same instant can pass the budget together.
pub async fn spent_today(conn: &mut PgConnection, now: OffsetDateTime) -> Result<u64, sqlx::Error> {
    let spent = sqlx::query_scalar!(
        r#"SELECT COALESCE(SUM(unpaid_microdollars), 0)::bigint AS "spent!" FROM usage_events
           WHERE unpaid_microdollars > 0 AND at >= date_trunc('day', $1::timestamptz, 'Europe/Paris')"#,
        now
    )
    .fetch_one(conn)
    .await?;
    Ok(u64::try_from(spent).unwrap_or(0))
}
