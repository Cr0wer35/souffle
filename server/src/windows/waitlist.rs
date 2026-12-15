//! The `windows_waitlist` table: one entry per mailbox, confirmed by its link or gone within 48 hours, gone after 24
//! months at most once confirmed. Only SHA-256 hashes of its links are stored; leaving deletes the row.

use sqlx::PgPool;

use crate::auth::address::Address;
use crate::auth::secret;

/// How long the confirmation link works. The daily purge removes the entry the next day at the latest: 48 hours.
const LINK_HOURS: i32 = 24;
/// Written in the privacy notice: one day less here, for a purge once a day.
const KEPT_MONTHS: i32 = 24;

/// The secrets of the links in the e-mail, of which only the hashes are stored.
pub struct Links {
    pub confirm: String,
    pub leave: String,
}

/// A new or still pending entry gets new links, and the phone given last: `Some`, to e-mail. A confirmed one is left as
/// it is: `None`, nothing to send. The visitor is told the same either way.
pub async fn join(pool: &PgPool, address: &Address, phone: Option<&str>) -> Result<Option<Links>, sqlx::Error> {
    let links = Links {
        confirm: secret::random_token(),
        leave: secret::random_token(),
    };
    // ON CONFLICT : aucune erreur d'unicité, dont le message citerait l'adresse.
    let pending = sqlx::query_scalar!(
        "INSERT INTO windows_waitlist (email, mailbox, phone, confirm_hash, leave_hash)
         VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT (mailbox) DO UPDATE
             SET email = EXCLUDED.email, phone = EXCLUDED.phone, confirm_hash = EXCLUDED.confirm_hash,
                 leave_hash = EXCLUDED.leave_hash, created_at = now()
             WHERE windows_waitlist.confirmed_at IS NULL
         RETURNING id",
        address.email,
        address.mailbox,
        phone,
        secret::digest(&links.confirm),
        secret::digest(&links.leave)
    )
    .fetch_optional(pool)
    .await?;
    Ok(pending.map(|_| links))
}

/// False when the link is unknown, or expired before it was used. Confirmed twice, the first date stays.
pub async fn confirm(pool: &PgPool, token: &str) -> Result<bool, sqlx::Error> {
    let confirmed = sqlx::query!(
        "UPDATE windows_waitlist SET confirmed_at = COALESCE(confirmed_at, now())
         WHERE confirm_hash = $1
           AND (confirmed_at IS NOT NULL OR created_at > now() - make_interval(hours => $2))",
        secret::digest(token),
        LINK_HOURS
    )
    .execute(pool)
    .await?;
    Ok(confirmed.rows_affected() == 1)
}

/// False when the link is unknown: the entry is already gone, or was asked for again since.
pub async fn leave(pool: &PgPool, token: &str) -> Result<bool, sqlx::Error> {
    let deleted = sqlx::query!(
        "DELETE FROM windows_waitlist WHERE leave_hash = $1",
        secret::digest(token)
    )
    .execute(pool)
    .await?;
    Ok(deleted.rows_affected() == 1)
}

/// Daily: the entries whose link expired unconfirmed, and the confirmed ones of 24 months. Returns how many went.
pub async fn forget(pool: &PgPool) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!(
        "DELETE FROM windows_waitlist
         WHERE (confirmed_at IS NULL AND created_at < now() - make_interval(hours => $1))
            OR confirmed_at < now() - make_interval(months => $2) + interval '1 day'",
        LINK_HOURS,
        KEPT_MONTHS
    )
    .execute(pool)
    .await?;
    Ok(deleted.rows_affected())
}

/// For the back office: how many will get the e-mail the day Windows is ready. A number, never an address.
pub async fn waiting(pool: &PgPool) -> Result<i64, sqlx::Error> {
    sqlx::query_scalar!(r#"SELECT count(*) AS "count!" FROM windows_waitlist WHERE confirmed_at IS NOT NULL"#)
        .fetch_one(pool)
        .await
}
