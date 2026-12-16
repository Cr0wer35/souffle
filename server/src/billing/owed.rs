//! The `payments_owed` table: each payment we owe back, on its own, once for ever. A withdrawal's, or one paid for nothing
//! that `sync` gives back. What became of it is read from the view `payments_owed_standing` (refunds that succeeded, paid
//! by hand, taken back by the bank), never stored apart: the api and `deploy/support.sh` read the same thing.

use sqlx::{PgConnection, PgExecutor};
use time::OffsetDateTime;
use uuid::Uuid;

use super::offer::Offer;

pub struct Owed {
    /// `pi_…`.
    pub payment: String,
    /// The withdrawal it belongs to; none for a payment given back for nothing.
    pub departure_id: Option<Uuid>,
    /// `Offer::as_str`.
    pub offer: String,
    /// Its refunds from then on are ours.
    pub since: OffsetDateTime,
}

impl Owed {
    /// Who the alert names: the request, or the payment itself.
    pub fn about(&self) -> String {
        self.departure_id
            .map_or_else(|| self.payment.clone(), |id| id.to_string())
    }
}

/// A payment to owe: what it bought and what is left of it.
pub struct Owing<'a> {
    pub payment: &'a str,
    pub offer: Offer,
    pub cents: i64,
}

/// Those not owed by anybody yet. The ones added.
pub async fn add(
    conn: &mut PgConnection,
    departure: Option<Uuid>,
    stripe_id: &str,
    owing: &[Owing<'_>],
    since: OffsetDateTime,
) -> Result<Vec<String>, sqlx::Error> {
    let mut added = Vec::new();
    for one in owing {
        let inserted = sqlx::query_scalar!(
            "INSERT INTO payments_owed (payment, stripe_id, departure_id, offer, cents, since)
             VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (payment) DO NOTHING RETURNING payment",
            one.payment,
            stripe_id,
            departure,
            one.offer.as_str(),
            one.cents,
            since
        )
        .fetch_optional(&mut *conn)
        .await?;
        added.extend(inserted);
    }
    Ok(added)
}

/// Not settled yet: of one withdrawal, or (`None`) every one given back for nothing.
pub async fn unsettled(executor: impl PgExecutor<'_>, departure: Option<Uuid>) -> Result<Vec<Owed>, sqlx::Error> {
    sqlx::query_as!(
        Owed,
        r#"SELECT o.payment, o.departure_id, o.offer, o.since
           FROM payments_owed o JOIN payments_owed_standing s USING (payment)
           WHERE NOT s.is_settled AND o.departure_id IS NOT DISTINCT FROM $1 ORDER BY o.created_at"#,
        departure
    )
    .fetch_all(executor)
    .await
}

pub async fn find(executor: impl PgExecutor<'_>, payment: &str) -> Result<Option<Owed>, sqlx::Error> {
    sqlx::query_as!(
        Owed,
        "SELECT payment, departure_id, offer, since FROM payments_owed WHERE payment = $1",
        payment
    )
    .fetch_optional(executor)
    .await
}

/// Every payment of a customer that is owed back, settled or not: from then on it gives nothing.
pub async fn payments(executor: impl PgExecutor<'_>, stripe_id: &str) -> Result<Vec<String>, sqlx::Error> {
    sqlx::query_scalar!("SELECT payment FROM payments_owed WHERE stripe_id = $1", stripe_id)
        .fetch_all(executor)
        .await
}

/// The try of its refunds, in their idempotency key.
pub async fn refund_try(executor: impl PgExecutor<'_>, payment: &str) -> Result<i32, sqlx::Error> {
    sqlx::query_scalar!("SELECT refund_try FROM payments_owed WHERE payment = $1", payment)
        .fetch_one(executor)
        .await
}

/// Stripe answered an error, which it would repeat under the same key, or a refund failed, which the same key would
/// answer again.
pub async fn next_try(executor: impl PgExecutor<'_>, payment: &str) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE payments_owed SET refund_try = refund_try + 1 WHERE payment = $1",
        payment
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// A dispute lost: the bank gave it back, nothing of ours to give.
pub async fn taken_back(executor: impl PgExecutor<'_>, payment: &str) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE payments_owed SET taken_back_at = COALESCE(taken_back_at, now()) WHERE payment = $1",
        payment
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// Where a payment owed stands, as our table says: never from the charge's `amount_refunded`, which Stripe does not say
/// it lowers when a refund fails.
pub struct Standing {
    pub is_settled: bool,
    /// A refund of it waits.
    pub waits: bool,
    /// Its refunds that failed.
    pub failed: i64,
}

pub async fn standing(executor: impl PgExecutor<'_>, payment: &str) -> Result<Standing, sqlx::Error> {
    sqlx::query_as!(
        Standing,
        r#"SELECT s.is_settled AS "is_settled!", s.waits AS "waits!",
                  (SELECT count(*) FROM refunds r WHERE r.payment = s.payment AND r.status = 'failed') AS "failed!"
           FROM payments_owed_standing s WHERE s.payment = $1"#,
        payment
    )
    .fetch_one(executor)
    .await
}

/// What a withdrawal gave back, for its acknowledgement.
pub struct Settled {
    /// By Stripe, to the means of payment of the purchase.
    pub by_card: i64,
    /// Outside Stripe (`deploy/support.sh settle`).
    pub by_hand: i64,
    /// What its payments had bought.
    pub offers: Vec<Offer>,
    /// A payment the bank gave back after a dispute.
    pub taken_back: bool,
}

pub async fn settled(executor: impl PgExecutor<'_>, departure: Uuid) -> Result<Settled, sqlx::Error> {
    let rows = sqlx::query!(
        r#"SELECT s.offer AS "offer!", s.given_cents AS "given!", s.by_hand_cents AS "by_hand!",
                  s.taken_back AS "taken_back!"
           FROM payments_owed_standing s JOIN payments_owed o USING (payment)
           WHERE s.departure_id = $1 ORDER BY o.created_at"#,
        departure
    )
    .fetch_all(executor)
    .await?;
    let mut offers: Vec<Offer> = rows.iter().filter_map(|row| Offer::from_code(&row.offer)).collect();
    offers.dedup();
    Ok(Settled {
        by_card: rows.iter().map(|row| row.given).sum(),
        by_hand: rows.iter().map(|row| row.by_hand).sum(),
        offers,
        taken_back: rows.iter().any(|row| row.taken_back),
    })
}

/// Daily: those given back for nothing, after three years as the withdrawals (`departure::forget_old`).
pub async fn forget_old(executor: impl PgExecutor<'_>) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!(
        "DELETE FROM payments_owed WHERE departure_id IS NULL AND created_at < now() - interval '3 years'"
    )
    .execute(executor)
    .await?;
    Ok(deleted.rows_affected())
}
