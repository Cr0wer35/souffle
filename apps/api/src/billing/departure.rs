//! The `departures` table: what somebody asked, when, and what came of it. Written before Stripe is asked, so that a
//! request whose answer was lost is finished or confirmed at night, never forgotten. Its e-mails are written from it.

use sqlx::{PgExecutor, PgPool};
use time::{OffsetDateTime, PrimitiveDateTime};
use uuid::Uuid;

use super::LAW_MAIL_TAKEN_FOR;
use super::customer;
use super::offer::Offer;
use super::owed::{self, Owing};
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
}

/// A stop written, before Stripe is asked.
pub struct Begun {
    pub id: Uuid,
    /// No stop asked before was waiting for its answer: a new request, whose reason is counted.
    pub is_new: bool,
}

/// Replaces a stop asked before and never confirmed: the last request is the one that counts.
pub async fn begin_stop(pool: &PgPool, stopping: &Stopping<'_>) -> Result<Begun, sqlx::Error> {
    sqlx::query_as!(
        Begun,
        r#"WITH dropped AS (DELETE FROM departures WHERE stripe_id = $1 AND action = $2 AND done_at IS NULL RETURNING id)
           INSERT INTO departures (stripe_id, action, asked_at, offers, cents, subscriptions, ends_at)
           VALUES ($1, $2, $3, ARRAY[$4::text], $5, $6, $7)
           RETURNING id, NOT EXISTS (SELECT FROM dropped) AS "is_new!""#,
        stopping.stripe_id,
        Departure::Stop.as_str(),
        stopping.asked_at,
        stopping.offer.as_str(),
        stopping.cents,
        &stopping.subscriptions,
        stopping.ends_at
    )
    .fetch_one(pool)
    .await
}

/// Done at Stripe: what was said of an earlier stop is not true any more. Nothing when the same end was already
/// acknowledged (asked twice).
pub async fn confirm_stop(pool: &PgPool, id: Uuid, ends_at: OffsetDateTime) -> Result<(), sqlx::Error> {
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
        return Ok(());
    };
    if row.said {
        sqlx::query!("DELETE FROM departures WHERE id = $1", id)
            .execute(&mut *tx)
            .await?;
        return tx.commit().await;
    }
    undo_stops_but(&mut *tx, &row.stripe_id, Some(id)).await?;
    sqlx::query!(
        "UPDATE departures SET done_at = now(), ends_at = $2 WHERE id = $1",
        id,
        ends_at
    )
    .execute(&mut *tx)
    .await?;
    tx.commit().await
}

/// What a request or the night is to take further, with the account whose turn it is.
pub struct Pending {
    pub id: Uuid,
    pub stripe_id: String,
    pub account_id: Option<Uuid>,
    pub asked_at: OffsetDateTime,
}

/// The stops asked and never confirmed, of one customer or of everybody (`None`), with the account whose turn it is.
pub async fn pending_stops(
    executor: impl PgExecutor<'_>,
    stripe_id: Option<&str>,
) -> Result<Vec<Pending>, sqlx::Error> {
    sqlx::query_as!(
        Pending,
        "SELECT d.id, d.stripe_id, c.account_id, d.asked_at FROM departures d JOIN customers c USING (stripe_id)
         WHERE d.action = $1 AND d.done_at IS NULL AND d.undone_at IS NULL AND ($2::text IS NULL OR d.stripe_id = $2)
         ORDER BY d.asked_at",
        Departure::Stop.as_str(),
        stripe_id
    )
    .fetch_all(executor)
    .await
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

/// A subscription found ending at Stripe that no stop written here explains: stopped there (Stripe's portal, which is
/// set without its cancel button: `deploy/RUNNING.md`, so this is a safety net), or asked here while it was already
/// ending. Written as done, to be acknowledged once for that end. Nothing while a stop of ours waits for Stripe's
/// answer: that one is confirmed by its request, or by the night.
///
/// Nothing either when a stop of this customer was undone since `read_at`, when what is written here was read at
/// Stripe: the subscription was resumed meanwhile, and what was read is no longer true. One living stop for an end
/// (`departures_one_living_stop`): two readings at once write one row.
pub async fn add_stop(pool: &PgPool, stopping: &Stopping<'_>, read_at: OffsetDateTime) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "INSERT INTO departures (stripe_id, action, asked_at, offers, cents, subscriptions, ends_at, done_at)
         SELECT $1, $2, $3, ARRAY[$4::text], $5, $6, $7, now()
         WHERE NOT EXISTS (SELECT FROM departures WHERE stripe_id = $1 AND action = $2
                               AND ((undone_at IS NULL AND (done_at IS NULL OR ends_at = $7)) OR undone_at >= $8))
         ON CONFLICT (stripe_id, ends_at) WHERE action = 'stop' AND done_at IS NOT NULL AND undone_at IS NULL
         DO NOTHING",
        stopping.stripe_id,
        Departure::Stop.as_str(),
        stopping.asked_at,
        stopping.offer.as_str(),
        stopping.cents,
        &stopping.subscriptions,
        stopping.ends_at,
        read_at
    )
    .execute(pool)
    .await?;
    Ok(())
}

/// A stop of today, done, or ended at Stripe and waiting for the rest (an unpaid invoice to void): asked again, the
/// same answer.
pub async fn just_stopped(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<bool, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT EXISTS(SELECT FROM departures WHERE stripe_id = $1 AND action = $2 AND undone_at IS NULL
               AND COALESCE(done_at, asked_at) > now() - interval '1 day') AS "stopped!""#,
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

/// These subscriptions are over (a withdrawal ended them): what was said of their end by a stop is not true any more.
/// The stop of another subscription stands.
pub async fn undo_stops_of(
    executor: impl PgExecutor<'_>,
    stripe_id: &str,
    subscriptions: &[String],
) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET undone_at = now() WHERE stripe_id = $1 AND action = $2 AND undone_at IS NULL
             AND subscriptions && $3",
        stripe_id,
        Departure::Stop.as_str(),
        subscriptions
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// Stripe renews it again (resumed at its portal): the stops done before that reading began are not true any more. A
/// stop confirmed after it began is newer than what it read.
pub async fn undo_stops_before(
    executor: impl PgExecutor<'_>,
    stripe_id: &str,
    read_at: OffsetDateTime,
) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET undone_at = now() WHERE stripe_id = $1 AND action = $2 AND undone_at IS NULL
             AND done_at < $3",
        stripe_id,
        Departure::Stop.as_str(),
        read_at
    )
    .execute(executor)
    .await?;
    Ok(())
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

/// A withdrawal: written when it is asked, with the payments it owes (`owed`) and the subscriptions it ends. Its money
/// (`done_at`) and Stripe's end of what it covers (`ended_at`) are followed apart; its access ended when it was asked.
pub struct Withdrawal {
    pub id: Uuid,
    pub stripe_id: String,
    pub asked_at: OffsetDateTime,
    /// Those it ends.
    pub subscriptions: Vec<String>,
    /// Every payment it owes is settled.
    pub is_done: bool,
    /// Every subscription it ends is over at Stripe.
    pub is_ended: bool,
}

/// What is open becomes a request of its own, with its own time: never joined to one asked before. In one transaction,
/// the request, the payments it owes (none owed already) and the end of their access here. `None` when nothing is new.
pub async fn open_withdrawal(
    pool: &PgPool,
    stripe_id: &str,
    open: &[&Purchase],
    asked_at: OffsetDateTime,
) -> Result<Option<Uuid>, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let id = sqlx::query_scalar!(
        "INSERT INTO departures (stripe_id, action, asked_at, offers) VALUES ($1, $2, $3, '{}') RETURNING id",
        stripe_id,
        Departure::Withdraw.as_str(),
        asked_at
    )
    .fetch_one(&mut *tx)
    .await?;
    let owing: Vec<Owing> = open.iter().map(|purchase| purchase.owing()).collect();
    let added = owed::add(&mut tx, Some(id), stripe_id, &owing, asked_at).await?;
    if added.is_empty() {
        return Ok(None);
    }
    let added: Vec<&&Purchase> = open.iter().filter(|purchase| added.contains(&purchase.id)).collect();
    let mut ends: Vec<String> = added
        .iter()
        .filter_map(|purchase| purchase.subscription.clone())
        .collect();
    ends.dedup();
    sqlx::query!("UPDATE departures SET subscriptions = $2 WHERE id = $1", id, &ends)
        .execute(&mut *tx)
        .await?;
    let for_life = added.iter().any(|purchase| purchase.offer == Offer::Lifetime);
    customer::withdrawn(&mut *tx, stripe_id, &ends, for_life).await?;
    tx.commit().await?;
    Ok(Some(id))
}

/// More that the request owes (paid for what it ends): its money is under way again.
pub async fn owe_more(pool: &PgPool, request: &Withdrawal, owing: &[Owing<'_>]) -> Result<(), sqlx::Error> {
    let mut tx = pool.begin().await?;
    let added = owed::add(&mut tx, Some(request.id), &request.stripe_id, owing, request.asked_at).await?;
    if !added.is_empty() {
        owed_again(&mut *tx, request.id).await?;
    }
    tx.commit().await
}

/// A customer's, not finished, the oldest first.
pub async fn unfinished(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Vec<Withdrawal>, sqlx::Error> {
    sqlx::query_as!(
        Withdrawal,
        r#"SELECT id, stripe_id, asked_at, subscriptions, done_at IS NOT NULL AS "is_done!",
                  ended_at IS NOT NULL AS "is_ended!"
           FROM departures WHERE stripe_id = $1 AND action = $2 AND (done_at IS NULL OR ended_at IS NULL)
           ORDER BY asked_at"#,
        stripe_id,
        Departure::Withdraw.as_str()
    )
    .fetch_all(executor)
    .await
}

/// The customers with a withdrawal not finished, and the account whose turn it is; the oldest request first.
pub struct Unfinished {
    pub stripe_id: String,
    pub account_id: Option<Uuid>,
}

pub async fn all_unfinished(executor: impl PgExecutor<'_>) -> Result<Vec<Unfinished>, sqlx::Error> {
    sqlx::query_as!(
        Unfinished,
        "SELECT d.stripe_id, c.account_id FROM departures d JOIN customers c USING (stripe_id)
         WHERE d.action = $1 AND (d.done_at IS NULL OR d.ended_at IS NULL)
         GROUP BY d.stripe_id, c.account_id ORDER BY min(d.asked_at)",
        Departure::Withdraw.as_str()
    )
    .fetch_all(executor)
    .await
}

/// Done once every payment it owes is settled. Whether it is, now.
pub async fn finish_money(executor: impl PgExecutor<'_>, id: Uuid) -> Result<bool, sqlx::Error> {
    sqlx::query_scalar!(
        r#"UPDATE departures d SET done_at = COALESCE(done_at, now())
           WHERE id = $1 AND NOT EXISTS (SELECT FROM payments_owed_standing s WHERE s.departure_id = d.id
                                             AND NOT s.is_settled)
           RETURNING done_at IS NOT NULL AS "done!""#,
        id
    )
    .fetch_optional(executor)
    .await
    .map(|done| done.unwrap_or(false))
}

/// Every subscription it ends is over at Stripe.
pub async fn ended(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET ended_at = COALESCE(ended_at, now()) WHERE id = $1",
        id
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// Money is owed again: a refund failed after it left, or more was paid for what it ends. Under way again; « parti » is
/// written again once it is settled, with what really went back, and no « reçue » after a « parti ».
pub async fn owed_again(executor: impl PgExecutor<'_>, id: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET done_at = NULL, receipt_mailed_at = COALESCE(receipt_mailed_at, mailed_at), mailed_at = NULL
         WHERE id = $1",
        id
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// The subscriptions every withdrawal of a customer ends: from its request on, they give nothing.
pub async fn withdrawn_subscriptions(
    executor: impl PgExecutor<'_>,
    stripe_id: &str,
) -> Result<Vec<String>, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT DISTINCT unnest(subscriptions) AS "subscription!" FROM departures WHERE stripe_id = $1 AND action = $2"#,
        stripe_id,
        Departure::Withdraw.as_str()
    )
    .fetch_all(executor)
    .await
}

/// A withdrawal of a customer to show: under way, or done within the day.
pub struct Shown {
    pub asked_at: OffsetDateTime,
    pub is_done: bool,
    /// What it is to give back: all that its payments paid, less what Stripe had given back before it and still
    /// holds, and what the bank gave back itself.
    pub owed_cents: i64,
    /// What went back for it, by Stripe or by hand.
    pub settled_cents: i64,
}

pub async fn shown(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Vec<Shown>, sqlx::Error> {
    sqlx::query_as!(
        Shown,
        r#"SELECT d.asked_at, d.done_at IS NOT NULL AS "is_done!", COALESCE(sum(greatest(s.cents - s.taken_back_cents, 0)), 0)::bigint AS "owed_cents!",
                  COALESCE(sum(s.given_cents + s.by_hand_cents), 0)::bigint AS "settled_cents!"
           FROM departures d LEFT JOIN payments_owed_standing s ON s.departure_id = d.id
           WHERE d.stripe_id = $1 AND d.action = $2 AND (d.done_at IS NULL OR d.done_at > now() - interval '1 day')
           GROUP BY d.id ORDER BY d.asked_at"#,
        stripe_id,
        Departure::Withdraw.as_str()
    )
    .fetch_all(executor)
    .await
}

/// What an acknowledgement says. The times are those of Paris.
pub struct Letter {
    /// Of the account, read now: kept nowhere else.
    pub email: String,
    pub action: String,
    pub offers: Vec<String>,
    pub asked_at: PrimitiveDateTime,
    pub ends_at: Option<PrimitiveDateTime>,
    /// A stop: what it costs.
    pub cents: i64,
    /// A withdrawal's « reçue », written first whatever became of its money; otherwise, what is done.
    pub is_receipt: bool,
    /// A withdrawal: Stripe stopped what it ends. Until then nothing says that no payment will be taken any more.
    pub is_ended: bool,
}

/// A withdrawal whose « reçue » did not leave, or what is done and not acknowledged; still true.
pub async fn owed(executor: impl PgExecutor<'_>, stripe_id: Option<&str>) -> Result<Vec<Uuid>, sqlx::Error> {
    sqlx::query_scalar!(
        "SELECT d.id FROM departures d JOIN customers c USING (stripe_id)
         WHERE d.undone_at IS NULL AND c.account_id IS NOT NULL
           AND ((d.action = $2 AND d.receipt_mailed_at IS NULL) OR (d.done_at IS NOT NULL AND d.mailed_at IS NULL))
           AND (d.mail_taken_at IS NULL OR d.mail_taken_at < now() - $3::text::interval)
           AND ($1::text IS NULL OR d.stripe_id = $1)
         ORDER BY d.asked_at",
        stripe_id,
        Departure::Withdraw.as_str(),
        LAW_MAIL_TAKEN_FOR
    )
    .fetch_all(executor)
    .await
}

/// `None` when another task has it.
pub async fn claim(executor: impl PgExecutor<'_>, id: Uuid) -> Result<Option<Letter>, sqlx::Error> {
    sqlx::query_as!(
        Letter,
        r#"UPDATE departures d SET mail_taken_at = now() FROM customers c, accounts a
           WHERE d.id = $1 AND d.undone_at IS NULL
             AND ((d.action = $2 AND d.receipt_mailed_at IS NULL) OR (d.done_at IS NOT NULL AND d.mailed_at IS NULL))
             AND (d.mail_taken_at IS NULL OR d.mail_taken_at < now() - $3::text::interval)
             AND c.stripe_id = d.stripe_id AND a.id = c.account_id
           RETURNING a.email, d.action, d.offers, d.cents, d.asked_at AT TIME ZONE 'Europe/Paris' AS "asked_at!",
                     d.ends_at AT TIME ZONE 'Europe/Paris' AS ends_at,
                     (d.action = $2 AND d.receipt_mailed_at IS NULL) AS "is_receipt!",
                     d.ended_at IS NOT NULL AS "is_ended!""#,
        id,
        Departure::Withdraw.as_str(),
        LAW_MAIL_TAKEN_FOR
    )
    .fetch_optional(executor)
    .await
}

/// It left: the receipt, or the acknowledgement of what is done. Not marked done when its money came back, or came back
/// and was settled again, after it was taken: what it said is no longer the end, and the next « parti » leaves.
pub async fn sent(executor: impl PgExecutor<'_>, id: Uuid, is_receipt: bool) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE departures SET mail_taken_at = NULL,
             receipt_mailed_at = CASE WHEN $2 THEN now() ELSE receipt_mailed_at END,
             mailed_at = CASE WHEN NOT $2 AND done_at <= mail_taken_at THEN now() ELSE mailed_at END
         WHERE id = $1",
        id,
        is_receipt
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
