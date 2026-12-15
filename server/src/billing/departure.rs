//! The `departures` table: what somebody asked, when, and what came of it. Its acknowledgement is written from it.

use sqlx::{PgExecutor, PgPool};
use time::OffsetDateTime;
use uuid::Uuid;

use super::offer::Offer;
use super::reason::Departure;

/// A subscription that stops.
pub struct Stopped<'a> {
    pub stripe_id: &'a str,
    pub offer: Offer,
    pub asked_at: OffsetDateTime,
    pub ends_at: OffsetDateTime,
}

/// `None` when that stop is already written: asked twice, one acknowledgement.
pub async fn add_stop(pool: &PgPool, stopped: &Stopped<'_>) -> Result<Option<Uuid>, sqlx::Error> {
    sqlx::query_scalar!(
        "INSERT INTO departures (stripe_id, action, asked_at, offers, ends_at, done_at)
         SELECT $1, $2, $3, ARRAY[$4::text], $5, now()
         WHERE NOT EXISTS (SELECT FROM departures WHERE stripe_id = $1 AND action = $2 AND ends_at = $5
                               AND undone_at IS NULL)
         RETURNING id",
        stopped.stripe_id,
        Departure::Stop.as_str(),
        stopped.asked_at,
        stopped.offer.as_str(),
        stopped.ends_at
    )
    .fetch_optional(pool)
    .await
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
