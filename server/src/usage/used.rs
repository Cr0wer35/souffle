//! What one account used over its span, read from `usage_events`. The day is the Europe/Paris calendar day: Postgres
//! converts with its own time zone database, summer and winter time included.

use sqlx::PgConnection;
use time::OffsetDateTime;
use uuid::Uuid;

use super::quota::{Span, StreamUse, Used};

/// Counted: the tokens handed out, in full (`seconds_allowed`) until their seconds are reported, so tokens minted in
/// parallel cannot exceed the limit; and what every text call cost, failed ones included.
pub async fn read(
    conn: &mut PgConnection,
    account_id: Uuid,
    span: Span,
    now: OffsetDateTime,
) -> Result<Used, sqlx::Error> {
    let week = match span {
        Span::Day => None,
        Span::Week { starts_at, resets_at } => Some((starts_at, resets_at)),
    };
    let sums = sqlx::query!(
        r#"WITH span AS (
               SELECT COALESCE($3::timestamptz, date_trunc('day', $2::timestamptz, 'Europe/Paris')) AS starts_at,
                      COALESCE($4::timestamptz,
                          (date_trunc('day', $2::timestamptz AT TIME ZONE 'Europe/Paris') + interval '1 day')
                              AT TIME ZONE 'Europe/Paris') AS resets_at
           ), used AS (
               SELECT kind, cost_microdollars, COALESCE(seconds_reported, seconds_allowed) AS seconds,
                      seconds_allowed IS NOT NULL AND status = 'ok' AS is_token
               FROM usage_events, span
               WHERE account_id = $1 AND at >= span.starts_at AND at < span.resets_at
           )
           SELECT (SELECT resets_at FROM span) AS "resets_at!",
               COALESCE(SUM(seconds) FILTER (WHERE is_token AND kind = 'dictation'), 0) AS "dictation_seconds!",
               COUNT(*) FILTER (WHERE is_token AND kind = 'dictation') AS "dictation_tokens!",
               COALESCE(SUM(seconds) FILTER (WHERE is_token AND kind = 'meeting_mic'), 0) AS "mic_seconds!",
               COUNT(*) FILTER (WHERE is_token AND kind = 'meeting_mic') AS "mic_tokens!",
               COALESCE(SUM(seconds) FILTER (WHERE is_token AND kind = 'meeting_system'), 0) AS "system_seconds!",
               COUNT(*) FILTER (WHERE is_token AND kind = 'meeting_system') AS "system_tokens!",
               COALESCE(SUM(cost_microdollars) FILTER (WHERE kind = 'messages'), 0)::bigint AS "text!"
           FROM used"#,
        account_id,
        now,
        week.map(|(starts_at, _)| starts_at),
        week.map(|(_, resets_at)| resets_at)
    )
    .fetch_one(&mut *conn)
    .await?;
    let stream = |seconds, tokens| StreamUse {
        seconds: clamp_u32(seconds),
        tokens: clamp_u32(tokens),
    };
    Ok(Used {
        dictation: stream(sums.dictation_seconds, sums.dictation_tokens),
        meeting_mic: stream(sums.mic_seconds, sums.mic_tokens),
        meeting_system: stream(sums.system_seconds, sums.system_tokens),
        text_microdollars: u64::try_from(sums.text).unwrap_or(0),
        active_meeting_tokens: active_meeting_tokens(conn, account_id, now).await?,
        by_the_week: week.is_some(),
        resets_at: sums.resets_at,
    })
}

/// Meeting tokens not reported yet whose socket may still be open: minted less than 15 minutes (the token's
/// life) plus its allowed length ago. Not tied to the span: a meeting may run past midnight.
async fn active_meeting_tokens(
    conn: &mut PgConnection,
    account_id: Uuid,
    now: OffsetDateTime,
) -> Result<u32, sqlx::Error> {
    let count = sqlx::query_scalar!(
        r#"SELECT COUNT(*) AS "count!" FROM usage_events
           WHERE account_id = $1 AND status = 'ok' AND kind IN ('meeting_mic', 'meeting_system')
             AND seconds_reported IS NULL
             AND at > $2::timestamptz - interval '15 minutes' - make_interval(secs => seconds_allowed)"#,
        account_id,
        now
    )
    .fetch_one(&mut *conn)
    .await?;
    Ok(clamp_u32(count))
}

fn clamp_u32(value: i64) -> u32 {
    u32::try_from(value.max(0)).unwrap_or(u32::MAX)
}
