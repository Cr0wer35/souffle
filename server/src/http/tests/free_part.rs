//! After the trial: a little every week, in place of nothing.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::{Answer, Api, Setup, count, sql, test_allowances, token_request};
use crate::usage::access::Allowances;

const END_THE_TRIAL: &str = "UPDATE accounts SET trial_ends_at = now() - interval '1 day'";
const A_WEEK_LATER: [&str; 2] = [
    "UPDATE accounts SET free_week_started_at = free_week_started_at - interval '7 days'",
    "UPDATE usage_events SET at = at - interval '7 days'",
];

async fn past_the_trial(api: &Api, pool: &PgPool) -> String {
    let session = api.sign_in("camille@example.fr").await;
    sql(pool, END_THE_TRIAL).await;
    session
}

/// One socket of `seconds`, opened then reported.
async fn speak(api: &Api, session: &str, purpose: &str, seconds: u32) -> Answer {
    let token = token_request(purpose);
    let report = json!({ "token_id": token["token_id"], "seconds": seconds });
    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(session), Some(token))
        .await;
    if answer.status == StatusCode::OK {
        api.call(Method::POST, "/v1/transcription/usage", Some(session), Some(report))
            .await;
    }
    answer
}

async fn write(api: &Api, session: &str) -> Answer {
    let text =
        json!({ "model": "claude-haiku-5-5", "max_tokens": 256, "messages": [{ "role": "user", "content": "a" }] });
    api.call(Method::POST, "/v1/messages", Some(session), Some(text)).await
}

async fn me(api: &Api, session: &str) -> Value {
    api.call(Method::GET, "/v1/me", Some(session), None).await.body
}

#[sqlx::test]
async fn eight_minutes_a_week_then_the_day_it_comes_back_then_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = past_the_trial(&api, &pool).await;

    let first = speak(&api, &session, "dictation", 470).await;
    let last = speak(&api, &session, "dictation", 60).await;
    let refused = speak(&api, &session, "dictation", 1).await;
    assert_eq!(api.upstream.received().len(), 2, "a refusal reaches no provider");
    let refusals = "SELECT count(*) FROM usage_events WHERE status = 'weekly_limit_reached'";
    assert_eq!(count(&pool, refusals).await, 1);
    let shown = me(&api, &session).await;
    for statement in A_WEEK_LATER {
        sql(&pool, statement).await;
    }
    let next_week = speak(&api, &session, "dictation", 60).await;

    assert_eq!(first.body["max_seconds"], 600, "{}", first.body);
    assert_eq!(
        last.body["max_seconds"], 600,
        "started under the limit, it ends normally"
    );
    assert_eq!(refused.status, StatusCode::PAYMENT_REQUIRED);
    assert_eq!(refused.body["code"], "weekly_limit_reached");
    assert_eq!(shown["plan"], "free");
    assert_eq!(shown["free_week"]["words_left"], 0);
    assert_eq!(shown["free_week"]["meeting_seconds_left"], 1800);
    assert_eq!(shown["free_week"]["resets_at"], refused.body["resets_at"]);
    let in_a_week =
        "SELECT count(*) FROM accounts WHERE free_week_started_at BETWEEN now() - interval '1 minute' AND now()";
    assert_eq!(next_week.status, StatusCode::OK);
    assert_eq!(count(&pool, in_a_week).await, 1, "a new week starts with its first use");
    assert_eq!(me(&api, &session).await["free_week"]["words_left"], 870);
}

#[sqlx::test]
async fn looking_at_the_account_starts_no_week(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = past_the_trial(&api, &pool).await;

    let shown = me(&api, &session).await;

    assert_eq!(
        shown["free_week"],
        json!({ "words_left": 1000, "meeting_seconds_left": 1800, "resets_at": null })
    );
    assert_eq!(
        count(&pool, "SELECT count(free_week_started_at) FROM accounts").await,
        0
    );
}

#[sqlx::test]
async fn half_an_hour_of_meeting_for_each_stream(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = past_the_trial(&api, &pool).await;

    for stream in ["meeting_mic", "meeting_system"] {
        assert_eq!(speak(&api, &session, stream, 1500).await.body["max_seconds"], 1800);
        assert_eq!(speak(&api, &session, stream, 300).await.body["max_seconds"], 300);
        assert_eq!(
            speak(&api, &session, stream, 1).await.body["code"],
            "weekly_limit_reached"
        );
    }
    assert_eq!(speak(&api, &session, "dictation", 1).await.status, StatusCode::OK);
}

/// Live correction asks for a text at every pause: without a limit of its own it would never stop.
#[sqlx::test]
async fn texts_are_counted_over_the_week_too(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = past_the_trial(&api, &pool).await;

    assert_eq!(write(&api, &session).await.status, StatusCode::OK);
    sql(&pool, "UPDATE usage_events SET cost_microdollars = 150000").await;
    let refused = write(&api, &session).await;

    assert_eq!(refused.body["code"], "weekly_limit_reached");
    assert!(refused.body["resets_at"].is_string(), "a text starts the week");
}

#[sqlx::test]
async fn dictations_asked_for_at_once_do_not_multiply_the_week(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = past_the_trial(&api, &pool).await;

    let mut asks = tokio::task::JoinSet::new();
    for _ in 0..8 {
        let ask = Some(token_request("dictation"));
        asks.spawn(api.send_owned(api.request(Method::POST, "/v1/transcription/token", Some(&session), ask)));
        let text =
            json!({ "model": "claude-haiku-5-5", "max_tokens": 9, "messages": [{ "role": "user", "content": "a" }] });
        asks.spawn(api.send_owned(api.request(Method::POST, "/v1/messages", Some(&session), Some(text))));
    }
    asks.join_all().await;

    let tokens = "SELECT count(*) FROM usage_events WHERE status = 'ok' AND kind = 'dictation'";
    assert_eq!(
        count(&pool, tokens).await,
        1,
        "one not reported yet holds the rest of the week"
    );
}

#[sqlx::test]
async fn the_free_part_has_its_own_budget(pool: PgPool) {
    let allowances = Allowances {
        free_daily_microdollars: 10_000,
        ..test_allowances()
    };
    let setup = Setup {
        allowances,
        ..Setup::default()
    };
    let api = Api::with(pool.clone(), setup).await;
    let free = past_the_trial(&api, &pool).await;
    let in_trial = api.sign_in("dominique@example.fr").await;

    let refused = speak(&api, &free, "dictation", 10).await;

    assert_eq!(refused.status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(refused.body["code"], "free_budget_reached");
    assert_eq!(
        count(&pool, "SELECT count(free_week_started_at) FROM accounts").await,
        0
    );
    assert_eq!(speak(&api, &in_trial, "dictation", 10).await.status, StatusCode::OK);
}

#[sqlx::test]
async fn deleting_the_account_does_not_bring_the_week_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = past_the_trial(&api, &pool).await;
    speak(&api, &session, "dictation", 480).await;
    for statement in [
        "UPDATE accounts SET free_week_started_at = free_week_started_at - interval '3 days'",
        "UPDATE usage_events SET at = at - interval '3 days'",
    ] {
        sql(&pool, statement).await;
    }
    let before = me(&api, &session).await;

    api.call(Method::DELETE, "/v1/me", Some(&session), None).await;
    crate::usage::record::forget_deleted_accounts(&pool).await.unwrap();
    let back = api.sign_in("camille@example.fr").await;

    assert_eq!(
        speak(&api, &back, "dictation", 1).await.body["code"],
        "weekly_limit_reached"
    );
    assert_eq!(me(&api, &back).await["free_week"], before["free_week"]);
}
