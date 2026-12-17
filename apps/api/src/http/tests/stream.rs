//! An answer relayed as it is written: what reaches the app, and what is recorded whatever happens on the way.

use std::time::Duration;

use axum::http::{Method, StatusCode};
use axum::response::Response;
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sqlx::PgPool;
use tower::ServiceExt;

use super::upstream::streamed_events;
use super::{Api, Setup};
use crate::relay::anthropic::Patience;

fn question() -> Value {
    json!({
        "model": "claude-sonnet-5-5",
        "max_tokens": 2000,
        "stream": true,
        "system": "Réponds sur la réunion.",
        "messages": [{ "role": "user", "content": [
            { "type": "text", "text": "La transcription.", "cache_control": { "type": "ephemeral" } },
            { "type": "text", "text": "Qui fait quoi ?" }
        ] }]
    })
}

async fn ask(api: &Api, session: &str) -> Response {
    let request = api.request(Method::POST, "/v1/messages", Some(session), Some(question()));
    api.router.clone().oneshot(request).await.unwrap()
}

/// The row gets its true cost once the provider is done, which may be after the app's last byte.
async fn recorded(pool: &PgPool) -> Value {
    for _ in 0..100 {
        let row: Option<Value> = sqlx::query_scalar("SELECT to_jsonb(u) FROM usage_events u WHERE status <> 'running'")
            .fetch_optional(pool)
            .await
            .unwrap();
        if let Some(row) = row {
            return row;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    panic!("no ended call");
}

#[sqlx::test]
async fn an_answer_reaches_the_app_piece_by_piece_unchanged(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(Duration::from_millis(20));

    let response = ask(&api, &session).await;

    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(response.headers()["content-type"], "text/event-stream; charset=utf-8");
    assert_eq!(response.headers()["cache-control"], "no-cache, no-transform");
    let mut body = response.into_body();
    let mut pieces = Vec::new();
    while let Some(frame) = body.frame().await {
        pieces.push(frame.unwrap().into_data().unwrap());
    }
    assert!(pieces.len() > 1, "the answer came in one piece");
    let events = streamed_events("claude-sonnet-5-5").concat();
    assert_eq!(String::from_utf8(pieces.concat()).unwrap(), events);
    let sent = &api.upstream.received()[0].body;
    assert_eq!(sent["stream"], true);
    assert_eq!(sent["messages"], question()["messages"]);
}

#[sqlx::test]
async fn its_tokens_are_counted_and_priced_with_the_cache(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    ask(&api, &session).await.into_body().collect().await.unwrap();

    let row = recorded(&pool).await;
    assert_eq!(row["input_tokens"], 120 + 400 + 2000);
    // (120 + 400 × 1,25 + 2000 ÷ 20) à 4 $ le million, 34 à 20 $.
    assert_eq!(row["cost_microdollars"], 720 * 2 + 34 * 10);
    assert_eq!(row["output_tokens"], 34);
    assert_eq!(row["model"], "claude-sonnet-5-5");
    assert_eq!(row["status"], "ok");
}

#[sqlx::test]
async fn an_app_that_leaves_midway_is_still_counted_and_keeps_its_slot_until_the_end(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(Duration::from_millis(60));

    for _ in 0..2 {
        let mut body = ask(&api, &session).await.into_body();
        body.frame().await.unwrap().unwrap();
        drop(body);
    }
    let third = ask(&api, &session).await;

    assert_eq!(third.status(), StatusCode::TOO_MANY_REQUESTS);
    sqlx::query("DELETE FROM usage_events WHERE status = 'rate_limited'")
        .execute(&pool)
        .await
        .unwrap();
    assert_eq!(recorded(&pool).await["output_tokens"], 34);
    // Les deux flux partis presque ensemble finissent presque ensemble.
    tokio::time::sleep(Duration::from_millis(200)).await;
    assert_eq!(
        ask(&api, &session).await.status(),
        StatusCode::OK,
        "the slots are given back"
    );
}

#[sqlx::test]
async fn a_stream_the_provider_breaks_breaks_for_the_app_too_and_is_counted(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.cut_streams_after(3);

    let received = ask(&api, &session).await.into_body().collect().await;

    assert!(received.is_err(), "a cut answer must not look finished");
    let row = recorded(&pool).await;
    assert_eq!(row["input_tokens"], 2520);
    assert_eq!(row["output_tokens"], 2000, "all it could have written");
    assert_eq!(row["status"], "ok");
}

#[sqlx::test]
async fn a_refusal_before_the_first_word_is_a_plain_error(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream
        .reply_with(StatusCode::from_u16(529).unwrap(), json!({ "type": "error" }));

    let body = question();
    let answer = api.call(Method::POST, "/v1/messages", Some(&session), Some(body)).await;

    assert_eq!(answer.body["code"], "upstream_unavailable", "{}", answer.body);
    let row = recorded(&pool).await;
    assert_eq!(row["status"], "upstream_unavailable");
    assert_eq!(row["cost_microdollars"], 0, "refused at once, never billed");
}

async fn impatient(pool: &PgPool, answer_ms: u64, silence_ms: u64) -> Api {
    let patience = Patience {
        answer: Duration::from_millis(answer_ms),
        silence: Duration::from_millis(silence_ms),
    };
    let setup = Setup {
        patience,
        ..Setup::default()
    };
    Api::with(pool.clone(), setup).await
}

#[sqlx::test]
async fn an_answer_that_keeps_coming_is_never_cut_for_its_length(pool: PgPool) {
    let api = impatient(&pool, 1000, 5000).await;
    let session = api.sign_in("camille@example.fr").await;
    // Sept événements : 1,75 s en tout, plus que la seconde donnée au premier.
    api.upstream.answer_after(Duration::from_millis(250));

    let received = ask(&api, &session).await.into_body().collect().await;

    let events = streamed_events("claude-sonnet-5-5").concat();
    assert_eq!(received.unwrap().to_bytes(), events);
    assert_eq!(recorded(&pool).await["output_tokens"], 34);
}

#[sqlx::test]
async fn a_stream_gone_silent_is_cut_and_charged_in_full(pool: PgPool) {
    let api = impatient(&pool, 1000, 100).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(Duration::from_millis(600));

    let received = ask(&api, &session).await.into_body().collect().await;

    assert!(received.is_err(), "a cut answer must not look finished");
    assert_eq!(recorded(&pool).await["output_tokens"], 2000);
}

#[sqlx::test]
async fn a_whole_answer_that_comes_too_late_is_charged_in_full(pool: PgPool) {
    let api = impatient(&pool, 100, 1000).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(Duration::from_millis(600));
    let mut body = question();
    body["stream"] = json!(false);

    let answer = api.call(Method::POST, "/v1/messages", Some(&session), Some(body)).await;

    assert_eq!(answer.body["code"], "upstream_unavailable", "{}", answer.body);
    let row = recorded(&pool).await;
    assert_eq!(row["status"], "upstream_unavailable");
    assert_eq!(row["output_tokens"], 2000);
    assert!(row["cost_microdollars"].as_i64().unwrap() >= 2000 * 10);
}
