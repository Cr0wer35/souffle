//! The accounts created in a period: whether they really started using Souffle, and where they came from. Numbers
//! only: never an address, an id, or the words of « Autre ».

use std::collections::BTreeMap;

use serde::Serialize;
use sqlx::PgPool;
use time::OffsetDateTime;

use super::stats::Period;

/// Among the accounts created in the period whose first seven days are over, those that dictated on three distinct
/// days within them (`docs/growth.md`).
#[derive(Debug, Serialize)]
pub struct Activation {
    pub activated: i64,
    pub eligible: i64,
}

/// What `sources` says of an account that did not answer.
const UNSAID: &str = "unsaid";

/// Days are Europe/Paris calendar days, as everywhere in the numbers: the day of creation is day 1, its first seven
/// days are days 1 to 7, and they are over once day 8 has begun in Paris. A day counts when at least one dictation was
/// served (`kind = 'dictation'`, `status = 'ok'`) after the account was created: a deleted account that comes back keeps
/// its id and the calls of its last week, which are not this account's start.
pub async fn activation(pool: &PgPool, period: &Period, now: OffsetDateTime) -> Result<Activation, sqlx::Error> {
    let row = sqlx::query!(
        r#"WITH newcomers AS (
               SELECT id, created_at, (created_at AT TIME ZONE 'Europe/Paris')::date AS first_day
               FROM accounts
               WHERE created_at >= $1::date::timestamp AT TIME ZONE 'Europe/Paris'
                   AND created_at < ($2::date + 1)::timestamp AT TIME ZONE 'Europe/Paris'
           ),
           eligible AS (
               SELECT * FROM newcomers WHERE (first_day + 7)::timestamp AT TIME ZONE 'Europe/Paris' <= $3
           ),
           days AS (
               SELECT e.id, COUNT(DISTINCT (u.at AT TIME ZONE 'Europe/Paris')::date) AS days
               FROM eligible e
               JOIN usage_events u ON u.account_id = e.id
                   AND u.kind = 'dictation' AND u.status = 'ok'
                   AND u.at >= e.created_at
                   AND u.at < (e.first_day + 7)::timestamp AT TIME ZONE 'Europe/Paris'
               GROUP BY e.id
           )
           SELECT (SELECT COUNT(*) FROM eligible) AS "eligible!",
                  (SELECT COUNT(*) FROM days WHERE days >= 3) AS "activated!""#,
        period.from,
        period.to,
        now
    )
    .fetch_one(pool)
    .await?;
    Ok(Activation {
        activated: row.activated,
        eligible: row.eligible,
    })
}

/// The accounts created in the period, by answer to « Comment avez-vous connu Souffle ? »; `unsaid` for no answer. A
/// code this build does not know yet is counted under its own name.
pub async fn sources(pool: &PgPool, period: &Period) -> Result<BTreeMap<String, i64>, sqlx::Error> {
    let rows = sqlx::query!(
        r#"SELECT COALESCE(source, $3) AS "source!", COUNT(*) AS "count!"
           FROM accounts
           WHERE created_at >= $1::date::timestamp AT TIME ZONE 'Europe/Paris'
               AND created_at < ($2::date + 1)::timestamp AT TIME ZONE 'Europe/Paris'
           GROUP BY 1"#,
        period.from,
        period.to,
        UNSAID
    )
    .fetch_all(pool)
    .await?;
    Ok(rows.into_iter().map(|row| (row.source, row.count)).collect())
}
