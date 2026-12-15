//! The `departures` table: what somebody asked, when, and what came of it. Written before Stripe is asked, so that a
//! request whose answer was lost is finished or confirmed at night, never forgotten. Its e-mails are written from it.

use sqlx::{PgExecutor, PgPool};
use time::{OffsetDateTime, PrimitiveDateTime};
use uuid::Uuid;

use super::offer::Offer;
use super::reason::Departure;
use super::withdrawal::Purchase;

/// A stop asked at Stripe, before its answer.
pub struct Stopping<'a> {
    pub stripe_id: &'a str,
    pub offer: Offer,
    /// What it costs now, at half price or not.
    pub cents: i64,
    pub subscriptions: Vec<String>,
    pub asked_at: OffsetDateTime,
    /// When it should end: the end of what is paid, or at once.
    pub ends_at: OffsetDateTime,
    /// `reason::code`.
    pub reason: &'static str,
}

/// Replaces a stop asked before and never confirmed: the last request is the one that counts.
pub async fn begin_stop(pool: &PgPool, stopping: &Stopping<'_>) -> Result<Uuid, sqlx::Error> {
    sqlx::query_scalar!(
        r#"WITH dropped AS (DELETE FROM departures WHERE stripe_id = $1 AND action = $2 AND done_at IS NULL)
           INSERT INTO departures (stripe_id, action, asked_at, offers, cents, subscriptions, ends_at, reason)
           VALUES ($1, $2, $3, ARRAY[$4::text], $5, $6, $7, $8) RETURNING id"#,
        stopping.stripe_id,
        Departure::Stop.as_str(),
        stopping.asked_at,
        stopping.offer.as_str(),
        stopping.cents,
        &stopping.subscriptions,
        stopping.ends_at,
        stopping.reason
    )
    .fetch_one(pool)
    .await
}

/// Done at Stripe: what was said of an earlier stop is not true any more. The reason, when this one is new; none when the
/// same end was already acknowledged (asked twice).
pub async fn confirm_stop(pool: &PgPool, id: Uuid, ends_at: OffsetDateTime) -> Result<Option<String>, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let row = sqlx::query!(
        r#"SELECT stripe_id, EXISTS(SELECT FROM departures o WHERE o.stripe_id = d.stripe_id AND o.action = d.action
               AND o.id <> d.id AND o.done_at IS NOT NULL AND o.undone_at IS NULL AND o.ends_at = $2) AS "said!"
           FROM departures d WHERE id = $1 AND done_at IS NULL AND undone_at IS NULL FOR UPDATE"#,
        id,
        ends_at
    )
    .fetch_optional(&mut *tx)
    .await?;
    let Some(row) = row else {
        return Ok(None);
    };
    if row.said {
        sqlx::query!("DELETE FROM departures WHERE id = $1", id)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        return Ok(None);
    }
    undo_stops_but(&mut *tx, &row.stripe_id, Some(id)).await?;
    let reason = taken_done(&mut *tx, id, Some(ends_at)).await?;
    tx.commit().await?;
    Ok(reason)
}

/// Every stop asked and never confirmed, with the account whose turn it is.
pub async fn pending_stops(executor: impl PgExecutor<'_>) -> Result<Vec<Pending>, sqlx::Error> {
    pending(executor, Departure::Stop).await
}

pub struct PendingStop {
    pub subscriptions: Vec<String>,
    pub ends_at: Option<OffsetDateTime>,
}

pub async fn pending_stop(executor: impl PgExecutor<'_>, id: Uuid) -> Result<Option<PendingStop>, sqlx::Error> {
    sqlx::query_as!(
        PendingStop,
        "SELECT subscriptions, ends_at FROM departures WHERE id = $1 AND done_at IS NULL AND undone_at IS NULL",
        id
    )
    .fetch_optional(executor)
    .await
}

/// Stripe did not stop it: the person was told so.
pub async fn drop_stop(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!("DELETE FROM departures WHERE id = $1 AND done_at IS NULL", id)
        .execute(executor)
        .await?;
    Ok(())
}

/// A subscription already ending, by the portal or a request whose answer was lost: acknowledged once for that end.
pub async fn add_stop(pool: &PgPool, stopping: &Stopping<'_>) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "INSERT INTO departures (stripe_id, action, asked_at, offers, cents, ends_at, done_at)
         SELECT $1, $2, $3, ARRAY[$4::text], $5, $6, now()
         WHERE NOT EXISTS (SELECT FROM departures WHERE stripe_id = $1 AND action = $2 AND ends_at = $6
                               AND done_at IS NOT NULL AND undone_at IS NULL)",
        stopping.stripe_id,
        Departure::Stop.as_str(),
        stopping.asked_at,
        stopping.offer.as_str(),
        stopping.cents,
        stopping.ends_at
    )
    .execute(pool)
    .await?;
    Ok(())
}

/// A stop of today, done: asked again, the same answer.
pub async fn just_stopped(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<bool, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT EXISTS(SELECT FROM departures WHERE stripe_id = $1 AND action = $2 AND undone_at IS NULL
               AND done_at > now() - interval '1 day') AS "stopped!""#,
        stripe_id,
        Departure::Stop.as_str()
    )
    .fetch_one(executor)
    .await
}

/// The subscription goes on: what was said of its end is not true any more, a stop not confirmed yet included, and the
/// next stop is a new one.
pub async fn undo_stops(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<(), sqlx::Error> {
    undo_stops_but(executor, stripe_id, None).await
}

async fn undo_stops_but(executor: impl PgExecutor<'_>, stripe_id: &str, but: Option<Uuid>) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET undone_at = now() WHERE stripe_id = $1 AND action = $2 AND undone_at IS NULL
             AND id IS DISTINCT FROM $3",
        stripe_id,
        Departure::Stop.as_str(),
        but
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// A withdrawal under way: written before any money moves, finished by the next request or the night, never forgotten.
pub struct Withdrawal {
    pub id: Uuid,
    pub asked_at: OffsetDateTime,
    /// The payments that go back (`pi_…`), and what each bought, in the same order.
    pub purchases: Vec<String>,
    pub offers: Vec<String>,
    /// Those it ends.
    pub subscriptions: Vec<String>,
    /// In the idempotency key of its refunds.
    pub refund_try: i32,
}

pub async fn unfinished(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Option<Withdrawal>, sqlx::Error> {
    sqlx::query_as!(
        Withdrawal,
        "SELECT id, asked_at, purchases, offers, subscriptions, refund_try FROM departures
         WHERE stripe_id = $1 AND action = $2 AND done_at IS NULL",
        stripe_id,
        Departure::Withdraw.as_str()
    )
    .fetch_optional(executor)
    .await
}

/// What a request or the night is to take further, with the account whose turn it is.
pub struct Pending {
    pub id: Uuid,
    pub stripe_id: String,
    pub account_id: Option<Uuid>,
    pub asked_at: OffsetDateTime,
}

pub async fn all_unfinished(executor: impl PgExecutor<'_>) -> Result<Vec<Pending>, sqlx::Error> {
    pending(executor, Departure::Withdraw).await
}

async fn pending(executor: impl PgExecutor<'_>, departure: Departure) -> Result<Vec<Pending>, sqlx::Error> {
    sqlx::query_as!(
        Pending,
        "SELECT d.id, d.stripe_id, c.account_id, d.asked_at FROM departures d JOIN customers c USING (stripe_id)
         WHERE d.action = $1 AND d.done_at IS NULL AND d.undone_at IS NULL ORDER BY d.asked_at",
        departure.as_str()
    )
    .fetch_all(executor)
    .await
}

/// What is asked now joins what was begun and not finished: the time of the first request is the one that counts, and
/// so does its reason.
pub async fn begin(
    pool: &PgPool,
    stripe_id: &str,
    begun: Option<Uuid>,
    purchases: &[&Purchase],
    reason: &str,
    asked_at: OffsetDateTime,
) -> Result<Withdrawal, sqlx::Error> {
    let ids: Vec<String> = purchases.iter().map(|purchase| purchase.id.clone()).collect();
    let offers: Vec<String> = purchases.iter().map(|p| p.offer.as_str().to_owned()).collect();
    let mut ends: Vec<String> = purchases.iter().filter_map(|p| p.subscription.clone()).collect();
    ends.dedup();
    sqlx::query_as!(
        Withdrawal,
        "INSERT INTO departures (id, stripe_id, action, asked_at, offers, purchases, subscriptions, cents, reason)
         VALUES (COALESCE($1, gen_random_uuid()), $2, $3, $4, $5, $6, $7, $8, $9)
         ON CONFLICT (id) DO UPDATE SET offers = departures.offers || EXCLUDED.offers,
             purchases = departures.purchases || EXCLUDED.purchases, cents = departures.cents + EXCLUDED.cents,
             subscriptions = ARRAY(SELECT DISTINCT unnest(departures.subscriptions || EXCLUDED.subscriptions))
         RETURNING id, asked_at, purchases, offers, subscriptions, refund_try",
        begun,
        stripe_id,
        Departure::Withdraw.as_str(),
        asked_at,
        &offers,
        &ids,
        &ends,
        purchases.iter().map(|purchase| purchase.cents).sum::<i64>(),
        reason
    )
    .fetch_one(pool)
    .await
}

/// Its money arrived, and what it ends is over. The reason, to count once.
pub async fn finish(pool: &PgPool, id: Uuid) -> Result<Option<String>, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let reason = taken_done(&mut *tx, id, None).await?;
    tx.commit().await?;
    Ok(reason)
}

/// Done now; its reason taken off the row, never kept beside a request once counted.
async fn taken_done(
    executor: impl PgExecutor<'_>,
    id: Uuid,
    ends_at: Option<OffsetDateTime>,
) -> Result<Option<String>, sqlx::Error> {
    sqlx::query_scalar!(
        "UPDATE departures d SET done_at = now(), ends_at = COALESCE($2, d.ends_at), reason = NULL
         FROM (SELECT id, reason FROM departures WHERE id = $1 FOR UPDATE) was WHERE d.id = was.id
         RETURNING was.reason",
        id,
        ends_at
    )
    .fetch_optional(executor)
    .await
    .map(Option::flatten)
}

/// A refund failed after it was done: under way again. Nothing more is written to the person; we are told.
pub async fn owed_again(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET done_at = NULL, refund_try = refund_try + 1,
             receipt_mailed_at = COALESCE(receipt_mailed_at, mailed_at, now())
         WHERE id = $1",
        id
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// Stripe answered an error, which it would repeat under the same key.
pub async fn next_try(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!("UPDATE departures SET refund_try = refund_try + 1 WHERE id = $1", id)
        .execute(executor)
        .await?;
    Ok(())
}

pub async fn bank_took_some(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!("UPDATE departures SET bank_took_some = true WHERE id = $1", id)
        .execute(executor)
        .await?;
    Ok(())
}

/// The payments of every withdrawal asked: from then on they give nothing, whatever becomes of their refund.
pub async fn withdrawn(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Vec<String>, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT DISTINCT unnest(purchases) AS "payment!" FROM departures WHERE stripe_id = $1 AND action = $2"#,
        stripe_id,
        Departure::Withdraw.as_str()
    )
    .fetch_all(executor)
    .await
}

/// The last withdrawal of a customer, under way, or done within the day.
pub struct Latest {
    pub id: Uuid,
    pub asked_at: OffsetDateTime,
    pub is_done: bool,
    /// What was owed when it was asked.
    pub cents: i64,
}

pub async fn latest(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Option<Latest>, sqlx::Error> {
    sqlx::query_as!(
        Latest,
        r#"SELECT id, asked_at, done_at IS NOT NULL AS "is_done!", cents FROM departures
           WHERE stripe_id = $1 AND action = $2 AND (done_at IS NULL OR done_at > now() - interval '1 day')
           ORDER BY asked_at DESC LIMIT 1"#,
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
    /// A stop: what it costs. A withdrawal: what was owed when it was asked.
    pub cents: i64,
    /// A withdrawal not done is told as received and under way.
    pub is_done: bool,
    pub bank_took_some: bool,
}

/// Taken by a task this long ago and not sent: the task is gone with the api.
const TAKEN_FOR: &str = "10 minutes";

/// Done and not acknowledged, or a withdrawal under way whose receipt did not leave; still true.
pub async fn owed(executor: impl PgExecutor<'_>, stripe_id: Option<&str>) -> Result<Vec<Uuid>, sqlx::Error> {
    sqlx::query_scalar!(
        "SELECT d.id FROM departures d JOIN customers c USING (stripe_id)
         WHERE d.undone_at IS NULL AND d.mailed_at IS NULL AND c.account_id IS NOT NULL
           AND (d.done_at IS NOT NULL OR (d.action = $2 AND d.receipt_mailed_at IS NULL))
           AND (d.mail_taken_at IS NULL OR d.mail_taken_at < now() - $3::text::interval)
           AND ($1::text IS NULL OR d.stripe_id = $1)
         ORDER BY d.asked_at",
        stripe_id,
        Departure::Withdraw.as_str(),
        TAKEN_FOR
    )
    .fetch_all(executor)
    .await
}

/// `None` when another task has it.
pub async fn claim(executor: impl PgExecutor<'_>, id: Uuid) -> Result<Option<Owed>, sqlx::Error> {
    sqlx::query_as!(
        Owed,
        r#"UPDATE departures d SET mail_taken_at = now() FROM customers c, accounts a
           WHERE d.id = $1 AND d.mailed_at IS NULL AND d.undone_at IS NULL
             AND (d.done_at IS NOT NULL OR (d.action = $2 AND d.receipt_mailed_at IS NULL))
             AND (d.mail_taken_at IS NULL OR d.mail_taken_at < now() - $3::text::interval)
             AND c.stripe_id = d.stripe_id AND a.id = c.account_id
           RETURNING a.email, d.action, d.offers, d.cents, d.asked_at AT TIME ZONE 'Europe/Paris' AS "asked_at!",
                     d.ends_at AT TIME ZONE 'Europe/Paris' AS ends_at, d.done_at IS NOT NULL AS "is_done!",
                     d.bank_took_some"#,
        id,
        Departure::Withdraw.as_str(),
        TAKEN_FOR
    )
    .fetch_optional(executor)
    .await
}

/// It left: the acknowledgement of what is done, or the receipt of what is under way.
pub async fn sent(executor: impl PgExecutor<'_>, id: Uuid, was_done: bool) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET mail_taken_at = NULL, mailed_at = CASE WHEN $2 THEN now() END,
             receipt_mailed_at = CASE WHEN $2 THEN receipt_mailed_at ELSE now() END
         WHERE id = $1",
        id,
        was_done
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// It did not leave.
pub async fn still_owed(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!("UPDATE departures SET mail_taken_at = NULL WHERE id = $1", id)
        .execute(executor)
        .await?;
    Ok(())
}

/// Daily. Three years (Mathis, 2026-12-15): what was asked and acknowledged can be shown for as long; the privacy notice
/// says it.
pub async fn forget_old(executor: impl PgExecutor<'_>) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!("DELETE FROM departures WHERE done_at < now() - interval '3 years'")
        .execute(executor)
        .await?;
    Ok(deleted.rows_affected())
}
