//! How fast dictations are cleaned up, what failed, and which versions are in use.

use serde::Serialize;
use sqlx::PgPool;

use super::stats::{Period, format_day};

/// The calls a person waits for: dictations and corrections. The notes of a meeting, written by a slower model, would
/// hide them.
const WAITED_FOR: &str = "claude-haiku-%";
/// Answers as intended, not failures.
const INTENDED: [&str; 3] = ["running", "weekly_limit_reached", "account_blocked"];

#[derive(Debug, Serialize)]
pub struct Performance {
    /// Half of the clean-ups are faster. `None`: there was none.
    pub median_ms: Option<i64>,
    /// 5 in 100 are slower.
    pub slowest_ms: Option<i64>,
    pub calls: i64,
    pub failed: i64,
    /// The most frequent first.
    pub failures: Vec<Failure>,
    pub days: Vec<Day>,
    /// Macs seen in the period, by the version each last used.
    pub versions: Vec<Version>,
}

#[derive(Debug, Serialize)]
pub struct Failure {
    pub code: String,
    pub count: i64,
}

#[derive(Debug, Serialize)]
pub struct Day {
    pub day: String,
    pub median_ms: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct Version {
    pub version: String,
    pub macs: i64,
}

pub async fn read(pool: &PgPool, period: &Period) -> Result<Performance, sqlx::Error> {
    let times = sqlx::query!(
        "SELECT round(percentile_cont(0.5) WITHIN GROUP (ORDER BY duration_ms))::bigint AS median,
                round(percentile_cont(0.95) WITHIN GROUP (ORDER BY duration_ms))::bigint AS slowest
         FROM usage_events
         WHERE status = 'ok' AND model LIKE $3
             AND at >= $1::date::timestamp AT TIME ZONE 'Europe/Paris'
             AND at < ($2::date + 1)::timestamp AT TIME ZONE 'Europe/Paris'",
        period.from,
        period.to,
        WAITED_FOR
    )
    .fetch_one(pool)
    .await?;
    let (calls, failures) = outcomes(pool, period).await?;
    Ok(Performance {
        median_ms: times.median,
        slowest_ms: times.slowest,
        calls,
        failed: failures.iter().map(|failure| failure.count).sum(),
        failures,
        days: days(pool, period).await?,
        versions: versions(pool, period).await?,
    })
}

/// How many calls, then those that failed, by code.
async fn outcomes(pool: &PgPool, period: &Period) -> Result<(i64, Vec<Failure>), sqlx::Error> {
    let intended = INTENDED.map(str::to_owned);
    let rows = sqlx::query!(
        r#"SELECT status, count(*) AS "count!" FROM usage_events
           WHERE status <> ALL($3)
               AND at >= $1::date::timestamp AT TIME ZONE 'Europe/Paris'
               AND at < ($2::date + 1)::timestamp AT TIME ZONE 'Europe/Paris'
           GROUP BY status ORDER BY count(*) DESC, status"#,
        period.from,
        period.to,
        &intended
    )
    .fetch_all(pool)
    .await?;
    let calls = rows.iter().map(|row| row.count).sum();
    let failures = rows.into_iter().filter(|row| row.status != "ok").map(|row| Failure {
        code: row.status,
        count: row.count,
    });
    Ok((calls, failures.collect()))
}

async fn days(pool: &PgPool, period: &Period) -> Result<Vec<Day>, sqlx::Error> {
    let rows = sqlx::query!(
        r#"SELECT d::date AS "day!",
                  round(percentile_cont(0.5) WITHIN GROUP (ORDER BY u.duration_ms))::bigint AS median
           FROM generate_series($1::date::timestamp, $2::date::timestamp, interval '1 day') AS d
           LEFT JOIN usage_events u ON u.status = 'ok' AND u.model LIKE $3
               AND u.at >= d AT TIME ZONE 'Europe/Paris'
               AND u.at < (d + interval '1 day') AT TIME ZONE 'Europe/Paris'
           GROUP BY d ORDER BY d"#,
        period.from,
        period.to,
        WAITED_FOR
    )
    .fetch_all(pool)
    .await?;
    let days = rows.into_iter().map(|row| Day {
        day: format_day(row.day),
        median_ms: row.median,
    });
    Ok(days.collect())
}

async fn versions(pool: &PgPool, period: &Period) -> Result<Vec<Version>, sqlx::Error> {
    sqlx::query_as!(
        Version,
        r#"SELECT app_version AS version, count(*) AS "macs!" FROM sessions
           WHERE last_seen_at >= $1::date::timestamp AT TIME ZONE 'Europe/Paris'
           GROUP BY app_version ORDER BY count(*) DESC, app_version DESC"#,
        period.from
    )
    .fetch_all(pool)
    .await
}
