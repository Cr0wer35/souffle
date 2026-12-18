//! The progress tables: one total per account, the batches already counted, the reset.
//! Reading the total, adding a batch and the reset take the lock of the account's row first: two Macs sending at once
//! are counted one after the other. The nightly purge of old batch ids does not: it changes no total.

use std::collections::BTreeMap;

use base64::Engine;
use base64::engine::general_purpose::STANDARD;
use serde::Serialize;
use sqlx::{PgConnection, PgPool};
use time::format_description::well_known::Rfc3339;
use time::{Date, Duration, UtcOffset};
use uuid::Uuid;

use super::shape::{Batch, Counts, DAY_FORMAT, MOST_APPS, MOST_BADGES, MOST_STYLES};
use crate::auth::secret;
use crate::auth::trial_history::HistoryKey;

/// The days the total gives one by one, today included; the active days before them come as runs.
const RECENT_DAYS: i64 = 371;
/// A batch sent again after that is counted again: a Mac sends within the hour, or at its next launch.
const BATCHES_KEPT_DAYS: i32 = 90;
/// New batches an account may send in 24 hours: a Mac sends about one an hour, a few more after a sign-in.
pub const MOST_BATCHES_A_DAY: i64 = 200;
/// Puts the keyed hashes of apps apart from any other use of the key.
const APP_PREFIX: &[u8] = b"progress-app:";

/// What the server holds of an account's progress, as the app reads it.
#[derive(Debug, Serialize)]
pub struct Total {
    account: Uuid,
    epoch: i32,
    /// 32 bytes in base64.
    salt: String,
    words: i64,
    dictations: i64,
    /// `[words, dictations]` of each active day of the last 371.
    days: BTreeMap<String, [i64; 2]>,
    /// The active days before them, as runs `[first day, length]`.
    older_days: Vec<(String, i64)>,
    styles: BTreeMap<String, [i64; 2]>,
    apps: i64,
    /// RFC 3339, in UTC.
    badges: BTreeMap<String, String>,
}

pub enum Sent {
    /// Counted now, or already counted before: nothing is added twice.
    Total(Total),
    /// Made before the account's last reset: nothing is added, the account's epoch is given.
    Reset { epoch: i32 },
    /// A new batch past `MOST_BATCHES_A_DAY`: nothing is added, the Mac sends it later.
    Limited,
}

/// The first read of an account draws its salt.
pub async fn total(pool: &PgPool, account_id: Uuid, today: Date) -> Result<Total, sqlx::Error> {
    let mut tx = pool.begin().await?;
    lock(&mut tx, account_id).await?;
    let total = read(&mut tx, account_id, today).await?;
    tx.commit().await?;
    Ok(total)
}

/// A batch already received is never refused nor counted again; a new one counts against the day's limit.
pub async fn add(
    pool: &PgPool,
    key: &HistoryKey,
    account_id: Uuid,
    batch: &Batch,
    today: Date,
) -> Result<Sent, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let epoch = lock(&mut tx, account_id).await?;
    if batch.epoch != epoch {
        return Ok(Sent::Reset { epoch });
    }
    let known = sqlx::query_scalar!(
        r#"SELECT EXISTS (SELECT 1 FROM progress_batches WHERE account_id = $1 AND id = $2) AS "known!""#,
        account_id,
        batch.id
    )
    .fetch_one(&mut *tx)
    .await?;
    if !known {
        let today_batches = sqlx::query_scalar!(
            r#"SELECT count(*) AS "count!" FROM progress_batches
               WHERE account_id = $1 AND received_at > now() - interval '24 hours'"#,
            account_id
        )
        .fetch_one(&mut *tx)
        .await?;
        if today_batches >= MOST_BATCHES_A_DAY {
            return Ok(Sent::Limited);
        }
        sqlx::query!(
            "INSERT INTO progress_batches (account_id, id) VALUES ($1, $2)",
            account_id,
            batch.id
        )
        .execute(&mut *tx)
        .await?;
        count(&mut tx, key, account_id, batch).await?;
    }
    let total = read(&mut tx, account_id, today).await?;
    tx.commit().await?;
    Ok(Sent::Total(total))
}

/// Empties the total and raises the epoch. `id`, drawn by the Mac when the person resets, is kept until the server
/// answers: the same id as the last reset erases nothing more (its answer was lost); any other erases, even from a Mac
/// that had not heard of a reset made since. The account's epoch after it.
pub async fn reset(pool: &PgPool, account_id: Uuid, id: Uuid) -> Result<i32, sqlx::Error> {
    let mut tx = pool.begin().await?;
    let current = lock(&mut tx, account_id).await?;
    let last = sqlx::query_scalar!(
        "SELECT last_reset_id FROM progress_accounts WHERE account_id = $1",
        account_id
    )
    .fetch_one(&mut *tx)
    .await?;
    if last == Some(id) {
        tx.commit().await?;
        return Ok(current);
    }
    sqlx::query!("DELETE FROM progress_days WHERE account_id = $1", account_id)
        .execute(&mut *tx)
        .await?;
    sqlx::query!("DELETE FROM progress_styles WHERE account_id = $1", account_id)
        .execute(&mut *tx)
        .await?;
    sqlx::query!("DELETE FROM progress_apps WHERE account_id = $1", account_id)
        .execute(&mut *tx)
        .await?;
    sqlx::query!("DELETE FROM progress_badges WHERE account_id = $1", account_id)
        .execute(&mut *tx)
        .await?;
    sqlx::query!("DELETE FROM progress_batches WHERE account_id = $1", account_id)
        .execute(&mut *tx)
        .await?;
    let raised = sqlx::query_scalar!(
        "UPDATE progress_accounts SET epoch = epoch + 1, words = 0, dictations = 0, last_reset_id = $2
         WHERE account_id = $1
         RETURNING epoch",
        account_id,
        id
    )
    .fetch_one(&mut *tx)
    .await?;
    tx.commit().await?;
    Ok(raised)
}

pub async fn forget_old_batches(pool: &PgPool) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!(
        "DELETE FROM progress_batches WHERE received_at < now() - make_interval(days => $1)",
        BATCHES_KEPT_DAYS
    )
    .execute(pool)
    .await?;
    Ok(deleted.rows_affected())
}

/// The account's epoch, its row made with a new salt if it had none, and locked until the end of the transaction.
async fn lock(conn: &mut PgConnection, account_id: Uuid) -> Result<i32, sqlx::Error> {
    sqlx::query!(
        "INSERT INTO progress_accounts (account_id, salt) VALUES ($1, $2) ON CONFLICT DO NOTHING",
        account_id,
        &secret::random_bytes()[..]
    )
    .execute(&mut *conn)
    .await?;
    sqlx::query_scalar!(
        "SELECT epoch FROM progress_accounts WHERE account_id = $1 FOR UPDATE",
        account_id
    )
    .fetch_one(conn)
    .await
}

async fn count(conn: &mut PgConnection, key: &HistoryKey, account_id: Uuid, batch: &Batch) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "UPDATE progress_accounts SET words = words + $2, dictations = dictations + $3 WHERE account_id = $1",
        account_id,
        batch.counts.words,
        batch.counts.dictations
    )
    .execute(&mut *conn)
    .await?;
    let (days, day_words, day_dictations) = columns(&batch.days);
    sqlx::query!(
        "INSERT INTO progress_days (account_id, day, words, dictations)
         SELECT $1::uuid, * FROM UNNEST($2::date[], $3::int8[], $4::int8[])
         ON CONFLICT (account_id, day) DO UPDATE
         SET words = progress_days.words + excluded.words, dictations = progress_days.dictations + excluded.dictations",
        account_id,
        &days,
        &day_words,
        &day_dictations
    )
    .execute(&mut *conn)
    .await?;
    let (styles, style_words, style_dictations) = columns(&batch.styles);
    // Une clé nouvelle n'entre que s'il reste de la place : le reste du lot compte quand même, sinon ce Mac
    // renverrait le même lot sans fin.
    sqlx::query!(
        "WITH sent AS (SELECT * FROM UNNEST($2::text[], $3::int8[], $4::int8[]) AS sent (style, words, dictations)),
              kept AS (SELECT * FROM sent WHERE EXISTS
                         (SELECT 1 FROM progress_styles held WHERE held.account_id = $1 AND held.style = sent.style)
                       UNION ALL
                       (SELECT * FROM sent WHERE NOT EXISTS
                          (SELECT 1 FROM progress_styles held WHERE held.account_id = $1 AND held.style = sent.style)
                        ORDER BY style
                        LIMIT GREATEST(0, $5 - (SELECT count(*) FROM progress_styles WHERE account_id = $1))))
         INSERT INTO progress_styles (account_id, style, words, dictations)
         SELECT $1::uuid, style, words, dictations FROM kept
         ON CONFLICT (account_id, style) DO UPDATE
         SET words = progress_styles.words + excluded.words,
             dictations = progress_styles.dictations + excluded.dictations",
        account_id,
        &styles,
        &style_words,
        &style_dictations,
        MOST_STYLES as i64
    )
    .execute(&mut *conn)
    .await?;
    sqlx::query!(
        "INSERT INTO progress_apps (account_id, hash)
         SELECT $1::uuid, hash FROM (SELECT DISTINCT unnest($2::text[]) AS hash) AS sent
         WHERE NOT EXISTS (SELECT 1 FROM progress_apps held WHERE held.account_id = $1 AND held.hash = sent.hash)
         ORDER BY hash
         LIMIT GREATEST(0, $3 - (SELECT count(*) FROM progress_apps WHERE account_id = $1))
         ON CONFLICT DO NOTHING",
        account_id,
        &kept_apps(key, account_id, &batch.apps),
        MOST_APPS as i64
    )
    .execute(&mut *conn)
    .await?;
    let (badges, earned): (Vec<_>, Vec<_>) = batch.badges.iter().cloned().unzip();
    sqlx::query!(
        "WITH sent AS (SELECT * FROM UNNEST($2::text[], $3::timestamptz[]) AS sent (badge, earned_at)),
              kept AS (SELECT * FROM sent WHERE EXISTS
                         (SELECT 1 FROM progress_badges held WHERE held.account_id = $1 AND held.badge = sent.badge)
                       UNION ALL
                       (SELECT * FROM sent WHERE NOT EXISTS
                          (SELECT 1 FROM progress_badges held WHERE held.account_id = $1 AND held.badge = sent.badge)
                        ORDER BY badge
                        LIMIT GREATEST(0, $4 - (SELECT count(*) FROM progress_badges WHERE account_id = $1))))
         INSERT INTO progress_badges (account_id, badge, earned_at)
         SELECT $1::uuid, badge, earned_at FROM kept
         ON CONFLICT (account_id, badge) DO UPDATE SET earned_at = LEAST(progress_badges.earned_at, excluded.earned_at)",
        account_id,
        &badges,
        &earned,
        MOST_BADGES as i64
    )
    .execute(conn)
    .await?;
    Ok(())
}

/// What is kept of each app: the Mac sends `sha256(salt ‖ name)` in hex, and the salt is in the database; that hex
/// text, keyed with a secret kept out of it and with the account, cannot be matched to a list of app names from a dump.
/// The same app always gives the same value for an account, so it still counts once.
fn kept_apps(key: &HistoryKey, account_id: Uuid, sent: &[String]) -> Vec<String> {
    sent.iter()
        .map(|hash| hex::encode(key.mac(&[APP_PREFIX, account_id.as_bytes(), hash.as_bytes()].concat())))
        .collect()
}

fn columns<K: Clone>(rows: &[(K, Counts)]) -> (Vec<K>, Vec<i64>, Vec<i64>) {
    let keys = rows.iter().map(|(key, _)| key.clone()).collect();
    let words = rows.iter().map(|(_, counts)| counts.words).collect();
    let dictations = rows.iter().map(|(_, counts)| counts.dictations).collect();
    (keys, words, dictations)
}

async fn read(conn: &mut PgConnection, account_id: Uuid, today: Date) -> Result<Total, sqlx::Error> {
    let account = sqlx::query!(
        "SELECT epoch, salt, words, dictations FROM progress_accounts WHERE account_id = $1",
        account_id
    )
    .fetch_one(&mut *conn)
    .await?;
    let days = sqlx::query!(
        "SELECT day, words, dictations FROM progress_days WHERE account_id = $1 ORDER BY day",
        account_id
    )
    .fetch_all(&mut *conn)
    .await?;
    let styles = sqlx::query!(
        "SELECT style, words, dictations FROM progress_styles WHERE account_id = $1",
        account_id
    )
    .fetch_all(&mut *conn)
    .await?;
    let apps = sqlx::query_scalar!(
        r#"SELECT count(*) AS "count!" FROM progress_apps WHERE account_id = $1"#,
        account_id
    )
    .fetch_one(&mut *conn)
    .await?;
    let badges = sqlx::query!(
        "SELECT badge, earned_at FROM progress_badges WHERE account_id = $1",
        account_id
    )
    .fetch_all(conn)
    .await?;
    let first_recent = today - Duration::days(RECENT_DAYS - 1);
    let (recent, older): (Vec<_>, Vec<_>) = days.into_iter().partition(|row| row.day >= first_recent);
    Ok(Total {
        account: account_id,
        epoch: account.epoch,
        salt: STANDARD.encode(&account.salt),
        words: account.words,
        dictations: account.dictations,
        days: recent
            .into_iter()
            .map(|row| (day_text(row.day), [row.words, row.dictations]))
            .collect(),
        older_days: runs(older.into_iter().map(|row| row.day))
            .into_iter()
            .map(|(first, length)| (day_text(first), length))
            .collect(),
        styles: styles
            .into_iter()
            .map(|row| (row.style, [row.words, row.dictations]))
            .collect(),
        apps,
        badges: badges
            .into_iter()
            .map(|row| {
                let earned = row.earned_at.to_offset(UtcOffset::UTC).format(&Rfc3339);
                (row.badge, earned.expect("a time of Postgres is an RFC 3339 time"))
            })
            .collect(),
    })
}

fn day_text(day: Date) -> String {
    day.format(DAY_FORMAT).expect("a date of Postgres is a YYYY-MM-DD day")
}

/// Days in order, as runs of consecutive days `(first day, length)`.
fn runs(days: impl Iterator<Item = Date>) -> Vec<(Date, i64)> {
    let mut runs: Vec<(Date, i64)> = Vec::new();
    for day in days {
        match runs.last_mut() {
            Some((first, length)) if *first + Duration::days(*length) == day => *length += 1,
            _ => runs.push((day, 1)),
        }
    }
    runs
}
