//! Who uses Souffle: when, how many times and at what cost. Never what they said: we do not have it.

use serde::Serialize;
use time::OffsetDateTime;

use super::AdminState;
use super::stats::euros;
use crate::usage::access::{Access, Rights};

/// The last ones to have used it. The page searches among them.
const MOST: i64 = 1000;

#[derive(Debug, Serialize)]
pub struct People {
    /// All the accounts, even past the ones listed.
    pub total: i64,
    pub people: Vec<Person>,
}

#[derive(Debug, Serialize)]
pub struct Person {
    pub email: String,
    /// As in `GET /v1/me`.
    pub plan: &'static str,
    #[serde(with = "time::serde::rfc3339")]
    pub trial_ends_at: OffsetDateTime,
    #[serde(with = "time::serde::rfc3339::option")]
    pub free_until: Option<OffsetDateTime>,
    /// The last call, whatever it was.
    #[serde(with = "time::serde::rfc3339::option")]
    pub last_used_at: Option<OffsetDateTime>,
    /// Over 30 days, like the cost.
    pub dictations: i64,
    pub estimated_cost_eur: f64,
}

pub async fn read(state: &AdminState, now: OffsetDateTime) -> Result<People, sqlx::Error> {
    let total = sqlx::query_scalar!(r#"SELECT count(*) AS "count!" FROM accounts"#)
        .fetch_one(&state.pool)
        .await?;
    let rows = sqlx::query!(
        r#"SELECT a.email, a.trial_ends_at, a.free_until, a.blocked_at, used.last AS "last?",
                  c.paid_until AS "paid_until?", c.lifetime_at AS "lifetime_at?",
                  COALESCE(used.dictations, 0) AS "dictations!", COALESCE(used.cost, 0) AS "cost!"
           FROM accounts a LEFT JOIN customers c ON c.account_id = a.id
           LEFT JOIN LATERAL (
               SELECT max(at) AS last,
                      count(*) FILTER (WHERE kind = 'dictation' AND status = 'ok' AND at > $2) AS dictations,
                      (sum(cost_microdollars) FILTER (WHERE at > $2))::bigint AS cost
               FROM usage_events WHERE account_id = a.id
           ) used ON true
           ORDER BY used.last DESC NULLS LAST, a.created_at DESC LIMIT $1"#,
        MOST,
        now - time::Duration::days(30)
    )
    .fetch_all(&state.pool)
    .await?;
    let people = rows.into_iter().map(|row| {
        let rights = Rights {
            blocked_at: row.blocked_at,
            free_until: row.free_until,
            trial_ends_at: row.trial_ends_at,
            // Only the name of the plan is shown, the same all week.
            free_week_started_at: None,
            paid_until: row.paid_until,
            lifetime_at: row.lifetime_at,
        };
        Person {
            email: row.email,
            plan: Access::of(&rights, now).plan(),
            trial_ends_at: row.trial_ends_at,
            free_until: row.free_until,
            last_used_at: row.last,
            dictations: row.dictations,
            estimated_cost_eur: euros(u64::try_from(row.cost).unwrap_or(0), state.eur_per_usd),
        }
    });
    Ok(People {
        total,
        people: people.collect(),
    })
}
