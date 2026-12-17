//! `GET /v1/admin/performance`: times and failures that can be checked by hand.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::back_office::{cookie, read};
use super::messages::haiku_body;
use super::{Api, sql};

const DAYS: &str = "/v1/admin/performance?from=2026-12-01&to=2026-12-03";

async fn call(pool: &PgPool, at: &str, model: &str, status: &str, duration: Option<i32>) {
    sqlx::query(
        "INSERT INTO usage_events (account_id, kind, model, status, duration_ms, at)
         VALUES (gen_random_uuid(), 'messages', $1, $2, $3, $4::timestamptz)",
    )
    .bind(model)
    .bind(status)
    .bind(duration)
    .bind(at)
    .execute(pool)
    .await
    .unwrap();
}

#[sqlx::test]
async fn the_times_are_those_found_by_hand(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    let haiku = "claude-haiku-5-5";
    for (at, duration) in [
        ("2026-12-01 10:00+01", 400),
        ("2026-12-01 11:00+01", 600),
        ("2026-12-03 10:00+01", 500),
        ("2026-12-03 11:00+01", 700),
        ("2026-12-03 23:59+01", 2000),
    ] {
        call(&pool, at, haiku, "ok", Some(duration)).await;
    }
    // Ni les notes d'une réunion, ni un échec, ni le lendemain à Paris.
    call(&pool, "2026-12-01 10:00+01", "claude-sonnet-5-5", "ok", Some(40_000)).await;
    call(&pool, "2026-12-01 10:00+01", haiku, "upstream_unavailable", Some(9_000)).await;
    call(&pool, "2026-12-04 00:00+01", haiku, "ok", Some(9_000)).await;

    let body = read(&api, DAYS, &cookie).await;

    assert_eq!(body["median_ms"], 600);
    // Entre 700 et 2000, aux quatre cinquièmes.
    assert_eq!(body["slowest_ms"], 1740);
    let days = body["days"].as_array().unwrap();
    let medians: Vec<&Value> = days.iter().map(|day| &day["median_ms"]).collect();
    assert_eq!(medians, [&json!(500), &Value::Null, &json!(700)]);
}

#[sqlx::test]
async fn an_ended_trial_is_not_a_failure(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;
    for status in [
        "ok",
        "ok",
        "upstream_unavailable",
        "upstream_unavailable",
        "daily_limit_reached",
        "weekly_limit_reached",
        "account_blocked",
        "running",
    ] {
        call(&pool, "2026-12-02 10:00+01", "claude-haiku-5-5", status, None).await;
    }

    let body = read(&api, DAYS, &cookie).await;

    assert_eq!((&body["calls"], &body["failed"]), (&json!(5), &json!(3)));
    let expected = json!([
        { "code": "upstream_unavailable", "count": 2 },
        { "code": "daily_limit_reached", "count": 1 }
    ]);
    assert_eq!(body["failures"], expected);
    assert_eq!(body["median_ms"], Value::Null);
}

#[sqlx::test]
async fn a_real_call_leaves_its_time_and_the_version_of_its_mac(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE sessions SET app_version = '0.1.0'").await;

    let answer = api
        .call(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()))
        .await;

    assert_eq!(answer.status, StatusCode::OK);
    let took: Option<i32> = sqlx::query_scalar("SELECT duration_ms FROM usage_events WHERE kind = 'messages'")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!((0..5_000).contains(&took.unwrap()), "{took:?}");
    let cookie = cookie(&api).await;
    let body = read(&api, DAYS, &cookie).await;
    assert_eq!(body["versions"], json!([{ "version": super::VERSION, "macs": 1 }]));
}
