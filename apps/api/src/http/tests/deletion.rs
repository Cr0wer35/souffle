//! What a deleted account leaves behind, and what it finds when it comes back.

use axum::http::{Method, StatusCode};
use sqlx::PgPool;

use super::{Api, count, sql, token_request};
use crate::auth::{secret, trial_history};
use crate::usage::record;

async fn delete(api: &Api, session: &str) {
    let deleted = api.call(Method::DELETE, "/v1/me", Some(session), None).await;
    assert_eq!(deleted.status, StatusCode::NO_CONTENT);
}

/// The code a dictation is refused with.
async fn refusal(api: &Api, session: &str) -> serde_json::Value {
    let ask = Some(token_request("dictation"));
    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(session), ask)
        .await;
    answer.body["code"].clone()
}

#[sqlx::test]
async fn nothing_that_names_the_person_is_kept(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.request_link("camille+autre@example.fr").await;
    sql(
        &pool,
        "INSERT INTO admin_actions (account_id, action, reason, done_by) SELECT id, 'extend', 'demandé au support', 'm'
         FROM accounts",
    )
    .await;
    let progress = serde_json::json!({
        "id": uuid::Uuid::new_v4(), "epoch": 0, "words": 12, "dictations": 1,
        "days": { "2026-12-17": [12, 1] }, "styles": { "mail": [12, 1] }, "apps": ["0".repeat(64)],
        "badges": { "first-breath": "2026-12-17T09:30:00Z" },
    });
    let sent = api
        .call(Method::POST, "/v1/me/progress/batches", Some(&session), Some(progress))
        .await;
    assert_eq!(sent.status, StatusCode::OK, "{}", sent.body);

    delete(&api, &session).await;

    for table in [
        "accounts",
        "sessions",
        "login_tokens",
        "admin_actions",
        "progress_accounts",
        "progress_days",
        "progress_styles",
        "progress_apps",
        "progress_badges",
        "progress_batches",
    ] {
        let rows: i64 = sqlx::query_scalar(sqlx::AssertSqlSafe(format!("SELECT count(*) FROM {table}")))
            .fetch_one(&pool)
            .await
            .unwrap();
        assert_eq!(rows, 0, "{table}");
    }
    let kept: String = sqlx::query_scalar("SELECT to_jsonb(h)::text FROM trial_history h")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!(!kept.contains("camille"), "{kept}");
    let bare_hash: i64 = sqlx::query_scalar("SELECT count(*) FROM trial_history WHERE mailbox_hash = $1")
        .bind(secret::digest("camille@example.fr"))
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(bare_hash, 0, "a hash anyone can compute names the person");
}

#[sqlx::test]
async fn past_calls_lose_the_account_at_once_and_those_of_the_week_seven_days_later(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let other = api.sign_in("dominique@example.fr").await;
    sql(
        &pool,
        "INSERT INTO usage_events (account_id, kind, status, at)
         SELECT id, 'messages', 'ok', at FROM accounts, unnest(ARRAY[now(), now() - interval '8 days']) AS at",
    )
    .await;
    let with_an_id = "SELECT count(account_id) FROM usage_events";

    delete(&api, &session).await;
    assert_eq!(count(&pool, with_an_id).await, 3, "its call of eight days ago");

    record::forget_deleted_accounts(&pool).await.unwrap();
    assert_eq!(count(&pool, with_an_id).await, 3, "the week is not over");
    sql(&pool, "UPDATE usage_events SET at = at - interval '7 days'").await;
    record::forget_deleted_accounts(&pool).await.unwrap();
    assert_eq!(count(&pool, with_an_id).await, 2, "only the account still there");
    assert_eq!(
        count(&pool, "SELECT count(*) FROM usage_events").await,
        4,
        "the totals stay"
    );
    assert_eq!(
        api.call(Method::GET, "/v1/me", Some(&other), None).await.status,
        StatusCode::OK
    );
}

#[sqlx::test]
async fn coming_back_brings_no_new_trial(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE accounts SET trial_ends_at = now() - interval '1 day'").await;

    delete(&api, &session).await;
    let session = api.sign_in("camille+encore@example.fr").await;

    let me = api.call(Method::GET, "/v1/me", Some(&session), None).await;
    assert_eq!(me.body["plan"], "free");
}

#[sqlx::test]
async fn coming_back_does_not_lift_a_block(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE accounts SET blocked_at = now()").await;

    delete(&api, &session).await;
    let back = api.sign_in("camille@example.fr").await;
    assert_eq!(refusal(&api, &back).await, "account_blocked");
    delete(&api, &back).await;
    let back = api.sign_in("camille@example.fr").await;

    assert_eq!(refusal(&api, &back).await, "account_blocked", "nor does doing it twice");
}

#[sqlx::test]
async fn coming_back_the_same_day_brings_no_new_allowance(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(
        &pool,
        "INSERT INTO usage_events (account_id, kind, seconds_allowed, seconds_reported, status)
         SELECT id, 'dictation', 3600, 3600, 'ok' FROM accounts",
    )
    .await;

    delete(&api, &session).await;
    let session = api.sign_in("camille@example.fr").await;

    assert_eq!(refusal(&api, &session).await, "daily_limit_reached");
}

#[sqlx::test]
async fn the_trace_of_a_deleted_account_goes_three_years_after_its_trial_or_its_block(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    delete(&api, &session).await;
    let session = api.sign_in("dominique@example.fr").await;
    delete(&api, &session).await;
    let left = || count(&pool, "SELECT count(*) FROM trial_history");

    // La page Confidentialité promet trois ans ; le ménage passe une fois par jour.
    sql(
        &pool,
        "UPDATE trial_history SET trial_ends_at = now() - interval '3 years' + interval '2 days'",
    )
    .await;
    assert_eq!(trial_history::forget_old(&pool).await.unwrap(), 0);
    sql(
        &pool,
        "UPDATE trial_history SET blocked_at = now() - interval '1 year'
                WHERE account_id = (SELECT account_id FROM trial_history LIMIT 1)",
    )
    .await;
    sql(
        &pool,
        "UPDATE trial_history SET trial_ends_at = now() - interval '3 years' + interval '23 hours'",
    )
    .await;
    assert_eq!(
        trial_history::forget_old(&pool).await.unwrap(),
        1,
        "a block keeps it three years after the block"
    );
    assert_eq!(left().await, 1);
}
