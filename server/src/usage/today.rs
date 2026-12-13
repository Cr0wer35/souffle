//! Today's usage of one account, read from `usage_events`. The day is the Europe/Paris calendar day: Postgres
//! converts with its own time zone database, summer and winter time included.

use sqlx::PgConnection;
use time::OffsetDateTime;
use uuid::Uuid;

use super::quota::{self, Today};

/// Counted: rows with status `ok`; an unreported token counts in full (`seconds_allowed`) until its seconds are
/// reported, so tokens minted in parallel cannot exceed the day.
pub async fn read(conn: &mut PgConnection, account_id: Uuid, now: OffsetDateTime) -> Result<Today, sqlx::Error> {
    let day = sqlx::query!(
        r#"WITH bounds AS (
               SELECT date_trunc('day', $2::timestamptz AT TIME ZONE 'Europe/Paris') AS local_midnight
           ), day AS (
               SELECT local_midnight AT TIME ZONE 'Europe/Paris' AS day_start,
                      (local_midnight + interval '1 day') AT TIME ZONE 'Europe/Paris' AS resets_at
               FROM bounds
           )
           SELECT day.day_start AS "day_start!", day.resets_at AS "resets_at!",
               COALESCE(SUM(COALESCE(u.seconds_reported, u.seconds_allowed)) FILTER (WHERE u.kind = 'dictation'), 0)
                   AS "dictation!",
               COALESCE(SUM(COALESCE(u.seconds_reported, u.seconds_allowed)) FILTER (WHERE u.kind = 'meeting_mic'), 0)
                   AS "meeting_mic!",
               COALESCE(SUM(COALESCE(u.seconds_reported, u.seconds_allowed)) FILTER (WHERE u.kind = 'meeting_system'), 0)
                   AS "meeting_system!",
               COUNT(u.id) FILTER (WHERE u.kind <> 'messages') AS "tokens!"
           FROM day
           LEFT JOIN usage_events u
               ON u.account_id = $1 AND u.status = 'ok' AND u.at >= day.day_start AND u.at < day.resets_at
           GROUP BY day.day_start, day.resets_at"#,
        account_id,
        now
    )
    .fetch_one(&mut *conn)
    .await?;
    Ok(Today {
        dictation_seconds: clamp_u32(day.dictation),
        meeting_mic_seconds: clamp_u32(day.meeting_mic),
        meeting_system_seconds: clamp_u32(day.meeting_system),
        text_microdollars: text_cost(conn, account_id, day.day_start, day.resets_at).await?,
        transcription_tokens: clamp_u32(day.tokens),
        active_meeting_tokens: active_meeting_tokens(conn, account_id, now).await?,
        resets_at: day.resets_at,
    })
}

/// Text spent today at each model's price (the model that answered, as recorded).
async fn text_cost(
    conn: &mut PgConnection,
    account_id: Uuid,
    day_start: OffsetDateTime,
    resets_at: OffsetDateTime,
) -> Result<u64, sqlx::Error> {
    let per_model = sqlx::query!(
        r#"SELECT COALESCE(model, '') AS "model!",
               COALESCE(SUM(input_tokens), 0) AS "input!", COALESCE(SUM(output_tokens), 0) AS "output!"
           FROM usage_events
           WHERE account_id = $1 AND kind = 'messages' AND status = 'ok' AND at >= $2 AND at < $3
           GROUP BY model"#,
        account_id,
        day_start,
        resets_at
    )
    .fetch_all(&mut *conn)
    .await?;
    let cost = per_model.iter().map(|row| {
        let input = u64::try_from(row.input).unwrap_or(0);
        let output = u64::try_from(row.output).unwrap_or(0);
        quota::cost_microdollars(&row.model, input, output)
    });
    Ok(cost.sum())
}

/// Meeting tokens not reported yet whose socket may still be open: minted less than 15 minutes (the token's
/// life) plus its allowed length ago. Not tied to the day: a meeting may run past midnight.
async fn active_meeting_tokens(
    conn: &mut PgConnection,
    account_id: Uuid,
    now: OffsetDateTime,
) -> Result<u32, sqlx::Error> {
    let count = sqlx::query_scalar!(
        r#"SELECT COUNT(*) AS "count!" FROM usage_events
           WHERE account_id = $1 AND status = 'ok' AND kind IN ('meeting_mic', 'meeting_system')
             AND seconds_reported IS NULL AND at <= $2
             AND at > $2 - interval '15 minutes' - make_interval(secs => seconds_allowed)"#,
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
