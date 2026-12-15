//! The `departures` table: what somebody asked, when, and what came of it. Its acknowledgement is written from it.

use sqlx::{PgExecutor, PgPool};
use time::{OffsetDateTime, PrimitiveDateTime};
use uuid::Uuid;

use super::offer::Offer;
use super::reason::Departure;
use super::withdrawal::Purchase;

/// A subscription that stops.
pub struct Stopped<'a> {
    pub stripe_id: &'a str,
    pub offer: Offer,
    pub asked_at: OffsetDateTime,
    pub ends_at: OffsetDateTime,
}

/// Nothing when that stop is already written: asked twice, one acknowledgement.
pub async fn add_stop(pool: &PgPool, stopped: &Stopped<'_>) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "INSERT INTO departures (stripe_id, action, asked_at, offers, ends_at, done_at)
         SELECT $1, $2, $3, ARRAY[$4::text], $5, now()
         WHERE NOT EXISTS (SELECT FROM departures WHERE stripe_id = $1 AND action = $2 AND ends_at = $5
                               AND undone_at IS NULL)",
        stopped.stripe_id,
        Departure::Stop.as_str(),
        stopped.asked_at,
        stopped.offer.as_str(),
        stopped.ends_at
    )
    .execute(pool)
    .await?;
    Ok(())
}

/// The subscription goes on: what was said of its end is not true any more, and the next stop is a new one.
pub async fn undo_stops(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET undone_at = now() WHERE stripe_id = $1 AND action = $2 AND undone_at IS NULL",
        stripe_id,
        Departure::Stop.as_str()
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// A withdrawal under way: written before any money moves, so that a failure half-way is finished, not forgotten.
pub struct Withdrawal {
    pub id: Uuid,
    pub asked_at: OffsetDateTime,
    /// At Stripe: `sub_…`, or `pi_…` for life.
    pub purchases: Vec<String>,
    /// What goes back, all together.
    pub cents: i64,
}

pub async fn unfinished(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Option<Withdrawal>, sqlx::Error> {
    sqlx::query_as!(
        Withdrawal,
        "SELECT id, asked_at, purchases, cents FROM departures
         WHERE stripe_id = $1 AND action = $2 AND done_at IS NULL",
        stripe_id,
        Departure::Withdraw.as_str()
    )
    .fetch_optional(executor)
    .await
}

/// Every customer with a withdrawal under way, and the account whose turn it is.
pub async fn all_unfinished(executor: impl PgExecutor<'_>) -> Result<Vec<(String, Option<Uuid>)>, sqlx::Error> {
    let rows = sqlx::query!(
        "SELECT d.stripe_id, c.account_id FROM departures d JOIN customers c USING (stripe_id)
         WHERE d.action = $1 AND d.done_at IS NULL",
        Departure::Withdraw.as_str()
    )
    .fetch_all(executor)
    .await?;
    Ok(rows.into_iter().map(|row| (row.stripe_id, row.account_id)).collect())
}

/// What is asked now joins what was begun and not finished: the time of the first request is the one that counts.
pub async fn begin(
    pool: &PgPool,
    stripe_id: &str,
    begun: Option<Uuid>,
    purchases: &[&Purchase],
    asked_at: OffsetDateTime,
) -> Result<Withdrawal, sqlx::Error> {
    let ids: Vec<String> = purchases.iter().map(|purchase| purchase.id.clone()).collect();
    let offers: Vec<String> = purchases.iter().map(|p| p.offer.as_str().to_owned()).collect();
    sqlx::query_as!(
        Withdrawal,
        "INSERT INTO departures (id, stripe_id, action, asked_at, offers, purchases, cents)
         VALUES (COALESCE($1, gen_random_uuid()), $2, $3, $4, $5, $6, $7)
         ON CONFLICT (id) DO UPDATE SET offers = departures.offers || EXCLUDED.offers,
             purchases = departures.purchases || EXCLUDED.purchases, cents = departures.cents + EXCLUDED.cents
         RETURNING id, asked_at, purchases, cents",
        begun,
        stripe_id,
        Departure::Withdraw.as_str(),
        asked_at,
        &offers,
        &ids,
        purchases.iter().map(|purchase| purchase.cents).sum::<i64>()
    )
    .fetch_one(pool)
    .await
}

pub async fn finish(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!("UPDATE departures SET done_at = now() WHERE id = $1", id)
        .execute(executor)
        .await?;
    Ok(())
}

/// One that never moved any money: the person was told it was not done.
pub async fn forget(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!("DELETE FROM departures WHERE id = $1 AND done_at IS NULL", id)
        .execute(executor)
        .await?;
    Ok(())
}

/// What went back within the day, for who asks again because the answer never reached them.
pub async fn just_given_back(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Option<i64>, sqlx::Error> {
    sqlx::query_scalar!(
        "SELECT cents FROM departures WHERE stripe_id = $1 AND action = $2 AND done_at > now() - interval '1 day'
         ORDER BY done_at DESC LIMIT 1",
        stripe_id,
        Departure::Withdraw.as_str()
    )
    .fetch_optional(executor)
    .await
}

/// What an acknowledgement says. The times are those of Paris.
pub struct Owed {
    /// Of the account, read now: kept nowhere else.
    pub email: String,
    pub action: String,
    pub offers: Vec<String>,
    pub asked_at: PrimitiveDateTime,
    pub ends_at: Option<PrimitiveDateTime>,
    pub cents: i64,
}

/// Done, not acknowledged yet, and still true.
pub async fn owed(executor: impl PgExecutor<'_>, stripe_id: Option<&str>) -> Result<Vec<Uuid>, sqlx::Error> {
    sqlx::query_scalar!(
        "SELECT d.id FROM departures d JOIN customers c USING (stripe_id)
         WHERE d.done_at IS NOT NULL AND d.undone_at IS NULL AND d.mailed_at IS NULL AND c.account_id IS NOT NULL
           AND ($1::text IS NULL OR d.stripe_id = $1)
         ORDER BY d.asked_at",
        stripe_id
    )
    .fetch_all(executor)
    .await
}

/// `None` when another task has it.
pub async fn claim(executor: impl PgExecutor<'_>, id: Uuid) -> Result<Option<Owed>, sqlx::Error> {
    sqlx::query_as!(
        Owed,
        r#"UPDATE departures d SET mailed_at = now() FROM customers c, accounts a
           WHERE d.id = $1 AND d.mailed_at IS NULL AND d.undone_at IS NULL
             AND c.stripe_id = d.stripe_id AND a.id = c.account_id
           RETURNING a.email, d.action, d.offers, d.cents, d.asked_at AT TIME ZONE 'Europe/Paris' AS "asked_at!",
                     d.ends_at AT TIME ZONE 'Europe/Paris' AS ends_at"#,
        id
    )
    .fetch_optional(executor)
    .await
}

/// It did not leave.
pub async fn still_owed(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!("UPDATE departures SET mailed_at = NULL WHERE id = $1", id)
        .execute(executor)
        .await?;
    Ok(())
}

/// Daily. A year is more than what a bank gives to dispute a payment; the privacy notice says it.
pub async fn forget_old(executor: impl PgExecutor<'_>) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!("DELETE FROM departures WHERE done_at < now() - interval '1 year'")
        .execute(executor)
        .await?;
    Ok(deleted.rows_affected())
}
