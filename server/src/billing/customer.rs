//! The `customers` table: who is who at Stripe, and what Stripe said last.

use serde::Serialize;
use sqlx::{PgConnection, PgExecutor, PgPool};
use time::OffsetDateTime;
use uuid::Uuid;

use super::offer::{LIFETIME_PLACES, Offer};
use super::paid::Paid;
use super::withdrawal::Purchase;

/// What the app shows of a running subscription.
#[derive(Debug, Serialize)]
pub struct SubscriptionShown {
    /// `month` or `year`.
    pub offer: String,
    /// `paid::State`.
    pub state: String,
    #[serde(with = "time::serde::rfc3339")]
    pub ends_at: OffsetDateTime,
}

impl SubscriptionShown {
    /// Stripe would take money again.
    pub fn can_stop(&self) -> bool {
        matches!(self.state.as_str(), "active" | "card_refused")
    }
}

pub async fn find(executor: impl PgExecutor<'_>, account_id: Uuid) -> Result<Option<String>, sqlx::Error> {
    sqlx::query_scalar!("SELECT stripe_id FROM customers WHERE account_id = $1", account_id)
        .fetch_optional(executor)
        .await
}

/// The customer of this account from now on: the one given, or the one it already had.
pub async fn add(executor: impl PgExecutor<'_>, account_id: Uuid, stripe_id: &str) -> Result<String, sqlx::Error> {
    sqlx::query_scalar!(
        "INSERT INTO customers (stripe_id, account_id) VALUES ($1, $2)
         ON CONFLICT (account_id) DO UPDATE SET account_id = excluded.account_id RETURNING stripe_id",
        stripe_id,
        account_id
    )
    .fetch_one(executor)
    .await
}

pub async fn all(executor: impl PgExecutor<'_>) -> Result<Vec<String>, sqlx::Error> {
    sqlx::query_scalar!("SELECT stripe_id FROM customers ORDER BY created_at")
        .fetch_all(executor)
        .await
}

pub struct Reading {
    /// The time of the database, taken before asking Stripe.
    pub started_at: OffsetDateTime,
    /// The row outlives a deleted account.
    pub has_account: bool,
}

/// `None` for a customer that is not ours.
pub async fn reading_starts(pool: &PgPool, stripe_id: &str) -> Result<Option<Reading>, sqlx::Error> {
    sqlx::query_as!(
        Reading,
        r#"SELECT clock_timestamp() AS "started_at!", a.id IS NOT NULL AS "has_account!"
           FROM customers c LEFT JOIN accounts a ON a.id = c.account_id WHERE c.stripe_id = $1"#,
        stripe_id
    )
    .fetch_optional(pool)
    .await
}

/// What a reading left.
pub enum Written {
    /// This customer has a lifetime place.
    Place,
    NoPlace,
    /// A reading that started later is already there.
    TooLate,
}

/// Any number, the same for every place given.
const PLACES: i64 = 7_346_120_020;

/// Written over whole. The last lifetime place goes to the first one written, whoever paid first: the lock makes two
/// payments at once wait for each other.
pub async fn write(
    pool: &PgPool,
    stripe_id: &str,
    paid: &Paid,
    read_at: OffsetDateTime,
) -> Result<Written, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let lifetime_at = match paid.for_life.first() {
        Some(bought) if has_place(&mut tx, stripe_id).await? => Some(bought.at),
        _ => None,
    };
    let running = paid.subscription;
    let written = sqlx::query!(
        "UPDATE customers SET offer = $2, state = $3, ends_at = $4, paid_until = $5, lifetime_at = $6, read_at = $7,
                place_taken_at = COALESCE(place_taken_at, $6), is_discounted = $8,
                stay_taken_at = COALESCE(stay_taken_at, CASE WHEN $9 THEN now() END), subscription = $10
         WHERE stripe_id = $1 AND read_at <= $7",
        stripe_id,
        running.map(|s| s.offer.as_str()),
        running.map(|s| s.state.as_str()),
        running.map(|s| s.ends_at),
        running.map(|s| s.paid_until),
        lifetime_at,
        read_at,
        paid.is_discounted,
        paid.took_half_price,
        paid.kept
    )
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(match (written.rows_affected(), lifetime_at) {
        (0, _) => Written::TooLate,
        (_, Some(_)) => Written::Place,
        (_, None) => Written::NoPlace,
    })
}

/// Written over whole too, after what was paid for nothing went back; nothing when a later reading wrote first.
pub async fn write_withdrawable(
    pool: &PgPool,
    stripe_id: &str,
    purchases: &[Purchase],
    read_at: OffsetDateTime,
) -> Result<(), sqlx::Error> {
    let mut tx = pool.begin().await?;
    let is_last = sqlx::query_scalar!(
        "SELECT stripe_id FROM customers WHERE stripe_id = $1 AND read_at = $2 FOR UPDATE",
        stripe_id,
        read_at
    )
    .fetch_optional(&mut *tx)
    .await?;
    if is_last.is_none() {
        return Ok(());
    }
    sqlx::query!("DELETE FROM withdrawable WHERE stripe_id = $1", stripe_id)
        .execute(&mut *tx)
        .await?;
    for purchase in purchases {
        sqlx::query!(
            "INSERT INTO withdrawable (purchase, stripe_id, closes_at, cents, lost_cents, offer, subscription,
                                       refunds_before)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
            purchase.id,
            stripe_id,
            purchase.closes_at,
            purchase.cents,
            purchase.lost_cents,
            purchase.offer.as_str(),
            purchase.subscription,
            purchase.refunds_before.as_deref()
        )
        .execute(&mut *tx)
        .await?;
    }
    tx.commit().await
}

/// A withdrawal is written: what it covers gives nothing from now on, Stripe or not (`sync` leaves it out from then on).
/// A reading begun before it is too late to write.
pub async fn withdrawn(
    executor: impl PgExecutor<'_>,
    stripe_id: &str,
    subscriptions: &[String],
    for_life: bool,
) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE customers SET read_at = clock_timestamp(),
                lifetime_at = CASE WHEN $3 THEN NULL ELSE lifetime_at END,
                offer = CASE WHEN subscription = ANY($2) THEN NULL ELSE offer END,
                state = CASE WHEN subscription = ANY($2) THEN NULL ELSE state END,
                ends_at = CASE WHEN subscription = ANY($2) THEN NULL ELSE ends_at END,
                paid_until = CASE WHEN subscription = ANY($2) THEN NULL ELSE paid_until END,
                is_discounted = is_discounted AND NOT COALESCE(subscription = ANY($2), false),
                subscription = CASE WHEN subscription = ANY($2) THEN NULL ELSE subscription END
         WHERE stripe_id = $1",
        stripe_id,
        subscriptions,
        for_life
    )
    .execute(executor)
    .await?;
    Ok(())
}

/// What was still open at that time, as Stripe said last, and not owed back already: each with the refunds Stripe said
/// in the same answer as what was left of it.
pub async fn open_at(
    executor: impl PgExecutor<'_>,
    stripe_id: &str,
    at: OffsetDateTime,
) -> Result<Vec<Purchase>, sqlx::Error> {
    let rows = sqlx::query!(
        "SELECT purchase, subscription, offer, closes_at, cents, lost_cents, refunds_before FROM withdrawable w
         WHERE stripe_id = $1 AND closes_at > $2
             AND NOT EXISTS (SELECT FROM payments_owed o WHERE o.payment = w.purchase)",
        stripe_id,
        at
    )
    .fetch_all(executor)
    .await?;
    let purchases = rows.into_iter().filter_map(|row| {
        Some(Purchase {
            id: row.purchase,
            subscription: row.subscription,
            offer: Offer::from_code(&row.offer)?,
            closes_at: row.closes_at,
            cents: row.cents,
            lost_cents: row.lost_cents,
            refunds_before: row.refunds_before,
        })
    });
    Ok(purchases.collect())
}

/// What can still be given back, all of it together: never what a request already owes, Stripe read again or not.
pub struct Withdrawable {
    /// The first instant that is too late for the first of it: past it, less goes back.
    pub closes_at: OffsetDateTime,
    pub cents: i64,
}

pub async fn withdrawable(
    executor: impl PgExecutor<'_>,
    account_id: Uuid,
) -> Result<Option<Withdrawable>, sqlx::Error> {
    let open = sqlx::query!(
        r#"SELECT min(w.closes_at) AS closes_at, COALESCE(sum(w.cents), 0)::bigint AS "cents!"
           FROM withdrawable w JOIN customers c USING (stripe_id) WHERE c.account_id = $1 AND w.closes_at > now()
             AND NOT EXISTS (SELECT FROM payments_owed o WHERE o.payment = w.purchase)"#,
        account_id
    )
    .fetch_one(executor)
    .await?;
    Ok(open.closes_at.map(|closes_at| Withdrawable {
        closes_at,
        cents: open.cents,
    }))
}

/// Two months at half price: for who pays by the month at the full price and has not stopped, once for ever.
pub async fn can_take_offer(executor: impl PgExecutor<'_>, account_id: Uuid) -> Result<bool, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT EXISTS(SELECT FROM customers WHERE account_id = $1 AND offer = 'month' AND state = 'active'
               AND paid_until > now() AND lifetime_at IS NULL AND NOT is_discounted AND stay_taken_at IS NULL) AS "can!""#,
        account_id
    )
    .fetch_one(executor)
    .await
}

/// Its own place, or one that is left.
async fn has_place(conn: &mut PgConnection, stripe_id: &str) -> Result<bool, sqlx::Error> {
    sqlx::query("SELECT pg_advisory_xact_lock($1)")
        .bind(PLACES)
        .execute(&mut *conn)
        .await?;
    let taken_by_others = sqlx::query_scalar!(
        r#"SELECT count(*) AS "taken!" FROM customers WHERE place_taken_at IS NOT NULL AND stripe_id <> $1"#,
        stripe_id
    )
    .fetch_one(conn)
    .await?;
    Ok(taken_by_others < LIFETIME_PLACES)
}

/// A card that was refused still shows past its days: Stripe goes on trying it, and only a new card settles that. None
/// beside a lifetime place: what is left of it runs out unseen.
pub async fn subscription(
    executor: impl PgExecutor<'_>,
    account_id: Uuid,
) -> Result<Option<SubscriptionShown>, sqlx::Error> {
    sqlx::query_as!(
        SubscriptionShown,
        r#"SELECT offer AS "offer!", state AS "state!", ends_at AS "ends_at!" FROM customers
           WHERE account_id = $1 AND offer IS NOT NULL AND lifetime_at IS NULL
             AND (paid_until > now() OR state = 'card_refused')"#,
        account_id
    )
    .fetch_optional(executor)
    .await
}

/// Whether Stripe would take money again, as far as we know here.
pub async fn renews(executor: impl PgExecutor<'_>, account_id: Uuid) -> Result<bool, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT EXISTS(SELECT FROM customers WHERE account_id = $1 AND state IN ('active', 'card_refused')) AS "renews!""#,
        account_id
    )
    .fetch_one(executor)
    .await
}

/// A place that was given back stays taken: the offer closes for good.
pub async fn lifetime_places_left(executor: impl PgExecutor<'_>) -> Result<i64, sqlx::Error> {
    let taken = sqlx::query_scalar!(r#"SELECT count(*) AS "taken!" FROM customers WHERE place_taken_at IS NOT NULL"#)
        .fetch_one(executor)
        .await?;
    Ok((LIFETIME_PLACES - taken).max(0))
}
