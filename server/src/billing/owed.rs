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

/// A payment to owe: what it bought and what is left of it, what the bank already took back of it included.
pub struct Owing<'a> {
    pub payment: &'a str,
    pub offer: Offer,
    pub cents: i64,
    /// After disputes it won, before it was owed.
    pub taken_back_cents: i64,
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
            "INSERT INTO payments_owed (payment, stripe_id, departure_id, offer, cents, taken_back_cents, since)
             VALUES ($1, $2, $3, $4, $5, $6, $7) ON CONFLICT (payment) DO NOTHING RETURNING payment",
            one.payment,
            stripe_id,
            departure,
            one.offer.as_str(),
            one.cents,
            one.taken_back_cents,
            since
        )
        .fetch_optional(&mut *conn)
        .await?;
        added.extend(inserted);
    }
    Ok(added)
}

/// Not settled yet, of one withdrawal.
pub async fn unsettled(executor: impl PgExecutor<'_>, departure: Uuid) -> Result<Vec<Owed>, sqlx::Error> {
    sqlx::query_as!(
        Owed,
        r#"SELECT o.payment, o.departure_id, o.offer, o.since
           FROM payments_owed o JOIN payments_owed_standing s USING (payment)
           WHERE NOT s.is_settled AND o.departure_id = $1 ORDER BY o.created_at"#,
        departure
    )
    .fetch_all(executor)
    .await
}

/// Not settled yet, among those given back for nothing: of one customer, or of everybody (`None`).
pub async fn unsettled_for_nothing(
    executor: impl PgExecutor<'_>,
    stripe_id: Option<&str>,
) -> Result<Vec<Owed>, sqlx::Error> {
    sqlx::query_as!(
        Owed,
        r#"SELECT o.payment, o.departure_id, o.offer, o.since
           FROM payments_owed o JOIN payments_owed_standing s USING (payment)
           WHERE NOT s.is_settled AND o.departure_id IS NULL AND ($1::text IS NULL OR o.stripe_id = $1)
           ORDER BY o.created_at"#,
        stripe_id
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

/// Among these payments, those given back outside Stripe, for good: nothing at Stripe says it, and the request that did
/// is forgotten after three years. They give nothing, and are never given back again.
pub async fn settled_by_hand(executor: impl PgExecutor<'_>, payments: &[String]) -> Result<Vec<String>, sqlx::Error> {
    sqlx::query_scalar!(
        "SELECT payment FROM payments_settled_by_hand WHERE payment = ANY($1)",
        payments
    )
    .fetch_all(executor)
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

/// What the bank gave back after the disputes it won, as Stripe says now: that much is not ours to give, no more.
pub async fn taken_back(executor: impl PgExecutor<'_>, payment: &str, cents: i64) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE payments_owed SET taken_back_cents = greatest(taken_back_cents, $2) WHERE payment = $1",
        payment,
        cents
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// What a turn at Stripe found of a payment owed. It decides what may be done by hand (`settle_by_hand`,
/// `retry_by_hand`, `deploy/support.sh`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Turn {
    /// Stripe may still give it back: asked, waiting, or it did not answer.
    Open,
    /// Stripe cannot: two refunds failed, nothing is left of it there, or it refuses. Ours to settle by hand, and for
    /// good: the api asks Stripe no more by itself. Only `retry_by_hand` lifts it.
    Blocked,
    /// The bank holds it: never settled by hand while it does, the bank may give it back itself.
    Disputed,
}

/// The block is kept from the first turn that found it, whatever the later ones find; the dispute, until a turn finds
/// none.
pub async fn turned(executor: impl PgExecutor<'_>, payment: &str, turn: Turn) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE payments_owed SET blocked_at = CASE WHEN $2 THEN COALESCE(blocked_at, now()) ELSE blocked_at END,
             disputed_at = CASE WHEN $3 THEN COALESCE(disputed_at, now()) END
         WHERE payment = $1 AND (($2 AND blocked_at IS NULL) OR (disputed_at IS NOT NULL) IS DISTINCT FROM $3)",
        payment,
        turn == Turn::Blocked,
        turn == Turn::Disputed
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
    /// What is still to give back, in cents.
    pub left_cents: i64,
    /// Blocked, or a part of it was settled by hand: the api asks Stripe for it no more by itself.
    pub asks_no_more: bool,
    /// Its block was lifted by hand, for one more ask.
    pub was_retried: bool,
    /// Its refunds that failed, since the block was last lifted.
    pub failed: i64,
}

pub async fn standing(executor: impl PgExecutor<'_>, payment: &str) -> Result<Standing, sqlx::Error> {
    sqlx::query_as!(
        Standing,
        r#"SELECT s.is_settled AS "is_settled!", s.waits AS "waits!", s.left_cents AS "left_cents!",
                  (o.blocked_at IS NOT NULL OR s.by_hand_cents > 0) AS "asks_no_more!",
                  o.retried_at IS NOT NULL AS "was_retried!",
                  (SELECT count(*) FROM refunds r WHERE r.payment = o.payment AND r.status = 'failed'
                       AND r.created_at > COALESCE(o.retried_at, '-infinity')) AS "failed!"
           FROM payments_owed_standing s JOIN payments_owed o USING (payment) WHERE o.payment = $1"#,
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
                  s.taken_back_cents > 0 AS "taken_back!"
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
