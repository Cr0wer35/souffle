//! `GET /v1/admin/stats`: only for a signed-in admin, and numbers only.

use axum::http::{Method, StatusCode};
use serde_json::json;
use sqlx::PgPool;
use time::OffsetDateTime;
use time::macros::format_description;

use super::{Api, Setup};

/// Listed in the test configuration with another case: `Mathis@Example.FR`.
const ADMIN: &str = "mathis@example.fr";

pub fn stats_path() -> String {
    // De la veille au lendemain en UTC : la journée de Paris en cours tombe dedans quelle que soit l'heure du test.
    let today = OffsetDateTime::now_utc().date();
    let day = |date: time::Date| date.format(format_description!("[year]-[month]-[day]")).unwrap();
    format!(
        "/v1/admin/stats?from={}&to={}",
        day(today.previous_day().unwrap()),
        day(today.next_day().unwrap())
    )
}

#[sqlx::test]
async fn stats_need_a_session(pool: PgPool) {
    let api = Api::new(pool).await;

    let answer = api.call(Method::GET, &stats_path(), None, None).await;

    assert_eq!(answer.status, StatusCode::UNAUTHORIZED);
    assert_eq!(answer.body["code"], "signed_out");
}

#[sqlx::test]
async fn stats_refuse_an_account_that_is_not_an_admin(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;

    let answer = api.call(Method::GET, &stats_path(), Some(&session), None).await;

    assert_eq!(answer.status, StatusCode::FORBIDDEN);
    assert_eq!(answer.body["code"], "forbidden");
}

#[sqlx::test]
async fn nobody_is_an_admin_when_the_list_is_empty(pool: PgPool) {
    let api = Api::with(
        pool,
        Setup {
            admins: "",
            ..Setup::default()
        },
    )
    .await;
    let session = api.sign_in(ADMIN).await;

    let answer = api.call(Method::GET, &stats_path(), Some(&session), None).await;

    assert_eq!(answer.status, StatusCode::FORBIDDEN);
}

#[sqlx::test]
async fn an_inverted_or_too_long_range_is_refused(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in(ADMIN).await;

    for query in [
        "from=2026-12-12&to=2026-12-01",
        "from=2025-01-01&to=2026-12-12",
        "from=hier&to=2026-12-12",
    ] {
        let answer = api
            .call(Method::GET, &format!("/v1/admin/stats?{query}"), Some(&session), None)
            .await;
        assert_eq!(answer.status, StatusCode::BAD_REQUEST, "{query}");
        assert_eq!(answer.body["code"], "invalid_request", "{query}");
    }
}

async fn usage(pool: &PgPool, email: &str, row: serde_json::Value) {
    sqlx::query(
        "INSERT INTO usage_events (account_id, kind, model, seconds_allowed, seconds_reported, input_tokens,
                                   output_tokens, cost_microdollars, status)
         SELECT a.id, r.kind, r.model, r.seconds_allowed, r.seconds_reported, r.input_tokens, r.output_tokens,
             COALESCE(r.cost, 0), r.status
         FROM accounts a, jsonb_to_record($2) AS r(kind text, model text, seconds_allowed int, seconds_reported int,
                                                     input_tokens int, output_tokens int, cost bigint, status text)
         WHERE a.email = $1",
    )
    .bind(email)
    .bind(row)
    .execute(pool)
    .await
    .unwrap();
}

#[sqlx::test]
async fn an_admin_gets_numbers_and_never_an_address(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in(ADMIN).await;
    api.sign_in("camille@example.fr").await;
    let user = "camille@example.fr";
    usage(
        &pool,
        user,
        json!({"kind": "dictation", "seconds_allowed": 900, "seconds_reported": 600, "cost": 36_667, "status": "ok"}),
    )
    .await;
    usage(
        &pool,
        user,
        json!({"kind": "meeting_mic", "seconds_allowed": 3600, "cost": 220_000, "status": "ok"}),
    )
    .await;
    usage(&pool, user, json!({"kind": "messages", "model": "claude-haiku-5-5", "input_tokens": 1000, "output_tokens": 200, "cost": 200, "status": "ok"})).await;
    usage(
        &pool,
        user,
        json!({"kind": "dictation", "status": "daily_limit_reached"}),
    )
    .await;
    usage(
        &pool,
        user,
        json!({"kind": "messages", "model": "claude-sonnet-5-5", "cost": 1000, "status": "upstream_unavailable"}),
    )
    .await;
    sqlx::query("UPDATE accounts SET trial_ends_at = now() - interval '1 second' WHERE email = $1")
        .bind(user)
        .execute(&pool)
        .await
        .unwrap();

    let answer = api.call(Method::GET, &stats_path(), Some(&session), None).await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert!(
        !String::from_utf8_lossy(&answer.raw).contains('@'),
        "no address in {}",
        answer.body
    );
    let body = &answer.body;
    assert_eq!(body["accounts_created"], 2);
    assert_eq!(body["trials_started"], 2);
    assert_eq!(body["trials_ended"], 1);
    assert_eq!(
        body["errors"],
        json!({"daily_limit_reached": 1, "upstream_unavailable": 1})
    );
    // Le coût gardé sur chaque ligne, appel échoué compris ; 0,5 € le dollar en test.
    assert_eq!(body["cost_microdollars"], 257_867);
    assert_eq!(body["estimated_cost_eur"], 0.13);
    let days = body["days"].as_array().unwrap();
    assert_eq!(days.len(), 3);
    let active: Vec<_> = days.iter().filter(|day| day["active_accounts"] != 0).collect();
    assert_eq!(active.len(), 1, "{days:?}");
    let today = active[0];
    assert_eq!(today["active_accounts"], 1);
    assert_eq!(today["dictation_seconds"], 600);
    assert_eq!(today["meeting_seconds"], 3600);
    assert_eq!(today["transcription_tokens"], 2);
    assert_eq!(today["input_tokens"], 1000);
    assert_eq!(today["output_tokens"], 200);
    assert_eq!(today["cost_microdollars"], 257_867);
}
