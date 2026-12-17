//! Who pays, what it brings and what each kind of access costs. Counted from `customers`, at the prices of
//! `billing::offer`: before Stripe's fees, and without the refunds made by hand in its dashboard.

use serde::Serialize;
use sqlx::PgPool;

use super::stats::Period;
use crate::billing::offer::{HalfPrice, Offer};
use crate::usage::budget::Budget;

/// Now, whatever the period. Each person is counted once: who bought for life is no subscriber.
#[derive(Debug, Serialize)]
pub struct Paying {
    pub month: i64,
    pub year: i64,
    /// Among the two above.
    pub card_refused: i64,
    pub lifetime: i64,
    /// What renews, for one month: a year counts for a twelfth, a stopped subscription or a refused card for nothing.
    pub monthly_cents: i64,
    /// Taken once, since the start.
    pub lifetime_cents: i64,
}

/// Over the period, in microdollars.
#[derive(Debug, Serialize)]
pub struct CostByAccess {
    pub trial: i64,
    pub friend: i64,
    pub free: i64,
    pub paying: i64,
}

pub async fn paying(pool: &PgPool) -> Result<Paying, sqlx::Error> {
    let row = sqlx::query!(
        r#"WITH running AS (
               SELECT offer, state, is_discounted FROM customers WHERE lifetime_at IS NULL AND paid_until > now()
           )
           SELECT COUNT(*) FILTER (WHERE offer = 'month') AS "month!",
               COUNT(*) FILTER (WHERE offer = 'year') AS "year!",
               COUNT(*) FILTER (WHERE state = 'card_refused') AS "card_refused!",
               COUNT(*) FILTER (WHERE offer = 'month' AND state = 'active') AS "renewing_month!",
               COUNT(*) FILTER (WHERE offer = 'month' AND state = 'active' AND is_discounted) AS "at_half_price!",
               COUNT(*) FILTER (WHERE offer = 'year' AND state = 'active') AS "renewing_year!",
               (SELECT COUNT(*) FROM customers WHERE lifetime_at IS NOT NULL) AS "lifetime!"
           FROM running"#
    )
    .fetch_one(pool)
    .await?;
    let by_the_month = row.renewing_month * Offer::Month.cents() - row.at_half_price * HalfPrice::CENTS_OFF;
    let renewing_a_year = by_the_month * 12 + row.renewing_year * Offer::Year.cents();
    Ok(Paying {
        month: row.month,
        year: row.year,
        card_refused: row.card_refused,
        lifetime: row.lifetime,
        monthly_cents: renewing_a_year / 12,
        lifetime_cents: row.lifetime * Offer::Lifetime.cents(),
    })
}

/// A call of somebody who pays has no shared budget, nor has a refused call, which costs nothing.
pub async fn cost_by_access(pool: &PgPool, period: &Period) -> Result<CostByAccess, sqlx::Error> {
    sqlx::query_as!(
        CostByAccess,
        r#"SELECT COALESCE(SUM(cost_microdollars) FILTER (WHERE budget = $3), 0)::bigint AS "trial!",
               COALESCE(SUM(cost_microdollars) FILTER (WHERE budget = $4), 0)::bigint AS "friend!",
               COALESCE(SUM(cost_microdollars) FILTER (WHERE budget = $5), 0)::bigint AS "free!",
               COALESCE(SUM(cost_microdollars) FILTER (WHERE budget IS NULL), 0)::bigint AS "paying!"
           FROM usage_events
           WHERE at >= $1::date::timestamp AT TIME ZONE 'Europe/Paris'
               AND at < ($2::date + 1)::timestamp AT TIME ZONE 'Europe/Paris'"#,
        period.from,
        period.to,
        Budget::Trials.as_str(),
        Budget::Testers.as_str(),
        Budget::Free.as_str()
    )
    .fetch_one(pool)
    .await
}
