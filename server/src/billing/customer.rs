//! The `customers` table: who is who at Stripe, and what Stripe said last.

use serde::Serialize;
use sqlx::{PgConnection, PgExecutor, PgPool};
use time::OffsetDateTime;
use uuid::Uuid;

use super::offer::LIFETIME_PLACES;
use super::paid::Paid;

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

pub async fn find(executor: impl PgExecutor<'_>, account_id: Uuid) -> Result<Option<String>, sqlx::Error> {
    sqlx::query_scalar!("SELECT stripe_id FROM customers WHERE account_id = $1", account_id)
        .fetch_optional(executor)
        .await
}

pub async fn add(conn: &mut PgConnection, account_id: Uuid, stripe_id: &str) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "INSERT INTO customers (stripe_id, account_id) VALUES ($1, $2)",
        stripe_id,
        account_id
    )
    .execute(conn)
    .await?;
    Ok(())
}

/// The time of the database, taken before asking Stripe; `None` for a customer that is not ours.
pub async fn reading_starts(pool: &PgPool, stripe_id: &str) -> Result<Option<OffsetDateTime>, sqlx::Error> {
    sqlx::query_scalar!(
        r#"SELECT clock_timestamp() AS "now!" FROM customers WHERE stripe_id = $1"#,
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
        "UPDATE customers SET offer = $2, state = $3, ends_at = $4, paid_until = $5, lifetime_at = $6, read_at = $7
         WHERE stripe_id = $1 AND read_at <= $7",
        stripe_id,
        running.map(|s| s.offer.as_str()),
        running.map(|s| s.state.as_str()),
        running.map(|s| s.ends_at),
        running.map(|s| s.paid_until),
        lifetime_at,
        read_at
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

/// Its own place, or one that is left.
async fn has_place(conn: &mut PgConnection, stripe_id: &str) -> Result<bool, sqlx::Error> {
    sqlx::query("SELECT pg_advisory_xact_lock($1)")
        .bind(PLACES)
        .execute(&mut *conn)
        .await?;
    let taken_by_others = sqlx::query_scalar!(
        r#"SELECT count(*) AS "taken!" FROM customers WHERE lifetime_at IS NOT NULL AND stripe_id <> $1"#,
        stripe_id
    )
    .fetch_one(conn)
    .await?;
    Ok(taken_by_others < LIFETIME_PLACES)
}

pub async fn subscription(
    executor: impl PgExecutor<'_>,
    account_id: Uuid,
) -> Result<Option<SubscriptionShown>, sqlx::Error> {
    sqlx::query_as!(
        SubscriptionShown,
        r#"SELECT offer AS "offer!", state AS "state!", ends_at AS "ends_at!" FROM customers
           WHERE account_id = $1 AND offer IS NOT NULL AND paid_until > now()"#,
        account_id
    )
    .fetch_optional(executor)
    .await
}

pub async fn lifetime_places_left(executor: impl PgExecutor<'_>) -> Result<i64, sqlx::Error> {
    let taken = sqlx::query_scalar!(r#"SELECT count(*) AS "taken!" FROM customers WHERE lifetime_at IS NOT NULL"#)
        .fetch_one(executor)
        .await?;
    Ok((LIFETIME_PLACES - taken).max(0))
}
