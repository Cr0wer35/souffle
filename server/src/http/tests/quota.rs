//! The trial and the daily allowances through the relay and `GET /v1/me`.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::{Api, sql, token_request};

fn dictation() -> Option<Value> {
    Some(token_request("dictation"))
}

fn haiku() -> Option<Value> {
    Some(json!({
        "model": "claude-haiku-5-5",
        "max_tokens": 256,
        "messages": [{ "role": "user", "content": "bonjour" }]
    }))
}

async fn statuses(pool: &PgPool) -> Vec<String> {
    sqlx::query_scalar("SELECT status FROM usage_events ORDER BY at")
        .fetch_all(pool)
        .await
        .unwrap()
}

#[sqlx::test]
async fn after_the_trial_nothing_reaches_the_providers(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE accounts SET trial_ends_at = now() - interval '1 day'").await;

    let token = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), dictation())
        .await;
    let text = api.call(Method::POST, "/v1/messages", Some(&session), haiku()).await;

    assert_eq!(token.status, StatusCode::PAYMENT_REQUIRED);
    assert_eq!(token.body["code"], "trial_over");
    assert_eq!(text.body["code"], "trial_over");
    assert!(api.upstream.received().is_empty());
    assert_eq!(statuses(&pool).await, ["trial_over", "trial_over"]);
}

#[sqlx::test]
async fn a_free_account_goes_past_a_trial_but_not_without_end(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(
        &pool,
        "UPDATE accounts SET free_until = now() + interval '1 month', trial_ends_at = now() - interval '1 year'",
    )
    .await;
    let an_hour = "INSERT INTO usage_events (account_id, kind, seconds_allowed, seconds_reported, status)
         SELECT id, 'dictation', 3600, 3600, 'ok' FROM accounts";
    sql(&pool, an_hour).await;
    let ask = async || {
        api.call(Method::POST, "/v1/transcription/token", Some(&session), dictation())
            .await
    };

    let past_a_trial = ask().await;
    let me = api.call(Method::GET, "/v1/me", Some(&session), None).await;
    for _ in 0..3 {
        sql(&pool, an_hour).await;
    }
    let past_four_hours = ask().await;

    assert_eq!(past_a_trial.body["max_seconds"], 600, "{}", past_a_trial.body);
    assert_eq!(me.body["plan"], "free");
    assert_eq!(me.body["limits"]["dictation_seconds"], 4 * 3600);
    assert_eq!(me.body["trial_days_left"], Value::Null);
    assert_eq!(past_four_hours.body["code"], "daily_limit_reached");
}

#[sqlx::test]
async fn a_blocked_account_is_told_so_and_reaches_no_provider(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE accounts SET blocked_at = now()").await;

    let token = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), dictation())
        .await;
    let text = api.call(Method::POST, "/v1/messages", Some(&session), haiku()).await;
    let me = api.call(Method::GET, "/v1/me", Some(&session), None).await;

    assert_eq!(token.status, StatusCode::FORBIDDEN);
    assert_eq!(token.body["code"], "account_blocked");
    assert_eq!(text.body["code"], "account_blocked");
    assert_eq!(me.body["plan"], "blocked");
    assert_eq!(me.body["limits"], Value::Null);
    assert!(api.upstream.received().is_empty());
}

#[sqlx::test]
async fn a_token_gets_only_what_is_left_of_the_day(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(
        &pool,
        "INSERT INTO usage_events (account_id, kind, seconds_allowed, seconds_reported, status)
                SELECT id, 'dictation', 3300, 3300, 'ok' FROM accounts",
    )
    .await;

    let token = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), dictation())
        .await;

    assert_eq!(token.body["max_seconds"], 300);
    assert!(
        api.upstream.received()[0]
            .path_and_query
            .ends_with("max_session_duration_seconds=300")
    );
}

#[sqlx::test]
async fn a_spent_day_answers_daily_limit_reached_with_the_reset_time(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(
        &pool,
        "INSERT INTO usage_events (account_id, kind, seconds_allowed, seconds_reported, status)
                SELECT id, 'dictation', 3600, 3600, 'ok' FROM accounts",
    )
    .await;

    let refused = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), dictation())
        .await;
    let meeting = api
        .call(
            Method::POST,
            "/v1/transcription/token",
            Some(&session),
            Some(token_request("meeting_mic")),
        )
        .await;

    assert_eq!(refused.status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(refused.body["code"], "daily_limit_reached");
    let resets_at = refused.body["resets_at"].as_str().expect("resets_at is given");
    assert!(
        resets_at.ends_with("T23:00:00Z") || resets_at.ends_with("T22:00:00Z"),
        "{resets_at}"
    );
    assert_eq!(meeting.status, StatusCode::OK, "meetings have their own allowance");
}

#[sqlx::test]
async fn me_shows_the_trial_and_today_against_the_limits(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(
        &pool,
        "INSERT INTO usage_events (account_id, kind, seconds_allowed, seconds_reported, status)
                SELECT id, 'dictation', 600, 42, 'ok' FROM accounts",
    )
    .await;

    let me = api.call(Method::GET, "/v1/me", Some(&session), None).await;

    assert_eq!(me.status, StatusCode::OK);
    assert_eq!(me.body["email"], "camille@example.fr");
    assert_eq!(me.body["plan"], "trial");
    assert_eq!(me.body["trial_days_left"], 15);
    assert_eq!(me.body["today"]["dictation_seconds"], 42);
    assert_eq!(me.body["today"]["meeting_seconds"], 0);
    assert!(me.body["today"]["resets_at"].is_string());
    assert_eq!(
        me.body["limits"],
        json!({ "dictation_seconds": 3600, "meeting_seconds": 10800, "text_microdollars": 500000 })
    );
}

#[sqlx::test]
async fn a_session_unused_for_90_days_is_signed_out(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE sessions SET last_seen_at = now() - interval '91 days'").await;

    let me = api.call(Method::GET, "/v1/me", Some(&session), None).await;

    assert_eq!(me.status, StatusCode::UNAUTHORIZED);
    assert_eq!(me.body["code"], "signed_out");
}

#[sqlx::test]
async fn tokens_asked_for_at_once_never_exceed_the_day(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let mut asks = tokio::task::JoinSet::new();
    for _ in 0..10 {
        let request = api.request(Method::POST, "/v1/transcription/token", Some(&session), dictation());
        asks.spawn(api.send_owned(request));
    }
    asks.join_all().await;

    let reserved: i64 =
        sqlx::query_scalar("SELECT COALESCE(SUM(seconds_allowed), 0) FROM usage_events WHERE status = 'ok'")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert!(reserved <= 3600, "{reserved} s handed out for a 3600 s day");
}
