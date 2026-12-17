//! Sessions end after 90 days without use (sliding); `last_seen_at` is written at most once an hour.

use sqlx::PgPool;
use time::OffsetDateTime;

use crate::auth::account;
use crate::auth::address::Address;
use crate::auth::session::{self, NewSession};
use crate::auth::trial_history::HistoryKey;

async fn open_session(pool: &PgPool) -> String {
    let mut conn = pool.acquire().await.unwrap();
    let key = HistoryKey::new("a-key-for-the-tests-of-32-characters").unwrap();
    let address = Address::parse("camille@example.fr").unwrap();
    let account = account::create(&mut conn, &key, &address).await.unwrap();
    let new = NewSession {
        account_id: account.id,
        device_name: "Mac de test",
        app_version: "0.2.0",
    };
    session::open(&mut conn, new).await.unwrap()
}

async fn last_seen(pool: &PgPool) -> OffsetDateTime {
    sqlx::query_scalar("SELECT last_seen_at FROM sessions")
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn set_last_seen(pool: &PgPool, interval: &str) {
    sqlx::query("UPDATE sessions SET last_seen_at = now() - $1::text::interval")
        .bind(interval)
        .execute(pool)
        .await
        .unwrap();
}

#[sqlx::test]
async fn a_session_used_within_90_days_lives_on_and_is_pushed_back(pool: PgPool) {
    let token = open_session(&pool).await;
    set_last_seen(&pool, "89 days").await;

    assert!(session::account_for(&pool, &token, None).await.unwrap().is_some());
    let seen = last_seen(&pool).await;
    assert!(
        OffsetDateTime::now_utc() - seen < time::Duration::minutes(1),
        "last_seen_at moved to now"
    );
}

#[sqlx::test]
async fn a_session_unused_for_90_days_is_signed_out(pool: PgPool) {
    let token = open_session(&pool).await;
    set_last_seen(&pool, "90 days 1 minute").await;

    assert_eq!(session::account_for(&pool, &token, None).await.unwrap(), None);
}

#[sqlx::test]
async fn last_seen_is_written_at_most_once_an_hour(pool: PgPool) {
    let token = open_session(&pool).await;
    set_last_seen(&pool, "30 minutes").await;
    let before = last_seen(&pool).await;

    session::account_for(&pool, &token, None).await.unwrap();

    assert_eq!(last_seen(&pool).await, before);
}

#[sqlx::test]
async fn an_unknown_token_has_no_account(pool: PgPool) {
    open_session(&pool).await;

    assert_eq!(session::account_for(&pool, &"0".repeat(64), None).await.unwrap(), None);
}
