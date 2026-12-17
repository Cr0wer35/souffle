//! `GET /v1/admin/stats`: who started using Souffle (dictated on 3 distinct days within its first 7), and where the
//! accounts came from. Days are Europe/Paris days: in November, Paris is UTC+1.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::admin::stats_path;
use super::{Api, sql};

const ADMIN: &str = "mathis@example.fr";
const NOVEMBER: &str = "/v1/admin/stats?from=2026-11-01&to=2026-11-30";

/// An account created at `created_at` (a Postgres timestamp with its zone).
async fn account(api: &Api, pool: &PgPool, email: &str, created_at: &str) {
    api.sign_in(email).await;
    sqlx::query("UPDATE accounts SET created_at = $2::timestamptz WHERE email = $1")
        .bind(email)
        .bind(created_at)
        .execute(pool)
        .await
        .unwrap();
}

/// A dictation served at each of these moments.
async fn dictated(pool: &PgPool, email: &str, moments: &[&str]) {
    called(pool, email, "dictation", "ok", moments).await;
}

async fn called(pool: &PgPool, email: &str, kind: &str, status: &str, moments: &[&str]) {
    for at in moments {
        sqlx::query(
            "INSERT INTO usage_events (account_id, kind, status, at)
             SELECT id, $2, $3, $4::timestamptz FROM accounts WHERE email = $1",
        )
        .bind(email)
        .bind(kind)
        .bind(status)
        .bind(at)
        .execute(pool)
        .await
        .unwrap();
    }
}

async fn stats(api: &Api, path: &str) -> Value {
    let session = api.sign_in(ADMIN).await;
    let answer = api.call(Method::GET, path, Some(&session), None).await;
    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    answer.body
}

#[sqlx::test]
async fn two_days_are_not_enough(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    account(&api, &pool, "camille@example.fr", "2026-11-02 10:00 Europe/Paris").await;
    dictated(
        &pool,
        "camille@example.fr",
        &[
            "2026-11-02 11:00 Europe/Paris",
            "2026-11-04 09:00 Europe/Paris",
            "2026-11-04 18:00 Europe/Paris",
        ],
    )
    .await;
    // Neither a refused dictation nor a meeting is a day of dictation.
    called(
        &pool,
        "camille@example.fr",
        "dictation",
        "daily_limit_reached",
        &["2026-11-05 09:00 Europe/Paris"],
    )
    .await;
    called(
        &pool,
        "camille@example.fr",
        "meeting_mic",
        "ok",
        &["2026-11-06 09:00 Europe/Paris"],
    )
    .await;

    let body = stats(&api, NOVEMBER).await;

    assert_eq!(body["activation"], json!({ "activated": 0, "eligible": 1 }));
}

#[sqlx::test]
async fn three_distinct_days_within_the_first_seven_activate(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    account(&api, &pool, "camille@example.fr", "2026-11-02 10:00 Europe/Paris").await;
    // Day 1 is the day of creation; the third day is day 7, at its very end.
    dictated(
        &pool,
        "camille@example.fr",
        &[
            "2026-11-02 10:05 Europe/Paris",
            "2026-11-05 12:00 Europe/Paris",
            "2026-11-08 23:30 Europe/Paris",
        ],
    )
    .await;
    account(&api, &pool, "dominique@example.fr", "2026-11-10 08:00 Europe/Paris").await;

    let body = stats(&api, NOVEMBER).await;

    assert_eq!(body["activation"], json!({ "activated": 1, "eligible": 2 }));
}

#[sqlx::test]
async fn a_third_day_after_the_seventh_does_not_count(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    account(&api, &pool, "camille@example.fr", "2026-11-02 10:00 Europe/Paris").await;
    dictated(
        &pool,
        "camille@example.fr",
        &[
            "2026-11-02 11:00 Europe/Paris",
            "2026-11-03 11:00 Europe/Paris",
            "2026-11-10 11:00 Europe/Paris",
        ],
    )
    .await;
    // Day 8 at half past midnight in Paris is still day 7 in UTC.
    account(&api, &pool, "dominique@example.fr", "2026-11-02 10:00 Europe/Paris").await;
    dictated(
        &pool,
        "dominique@example.fr",
        &[
            "2026-11-02 11:00 Europe/Paris",
            "2026-11-03 11:00 Europe/Paris",
            "2026-11-08 23:30 UTC",
        ],
    )
    .await;

    let body = stats(&api, NOVEMBER).await;

    assert_eq!(body["activation"], json!({ "activated": 0, "eligible": 2 }));
}

#[sqlx::test]
async fn days_are_counted_in_paris_time(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    account(&api, &pool, "camille@example.fr", "2026-11-02 10:00 Europe/Paris").await;
    // One UTC day, two Paris days: 23:30 on the 3rd and 00:30 on the 4th.
    dictated(
        &pool,
        "camille@example.fr",
        &[
            "2026-11-02 11:00 Europe/Paris",
            "2026-11-03 22:30 UTC",
            "2026-11-03 23:30 UTC",
        ],
    )
    .await;
    // Two Paris days that are three UTC days would not be enough: 00:30 and 23:30 on the same Paris day.
    account(&api, &pool, "dominique@example.fr", "2026-11-01 23:00 UTC").await;
    dictated(
        &pool,
        "dominique@example.fr",
        &["2026-11-01 23:30 UTC", "2026-11-02 22:30 UTC", "2026-11-04 12:00 UTC"],
    )
    .await;

    let body = stats(&api, NOVEMBER).await;

    assert_eq!(body["activation"], json!({ "activated": 1, "eligible": 2 }));
}

#[sqlx::test]
async fn calls_from_before_the_account_was_created_do_not_count(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    // A deleted account that comes back keeps its id, and its calls of the week before.
    account(&api, &pool, "camille@example.fr", "2026-11-03 18:00 Europe/Paris").await;
    dictated(
        &pool,
        "camille@example.fr",
        &[
            "2026-11-01 11:00 Europe/Paris",
            "2026-11-02 11:00 Europe/Paris",
            "2026-11-03 11:00 Europe/Paris",
            "2026-11-04 11:00 Europe/Paris",
        ],
    )
    .await;

    let body = stats(&api, NOVEMBER).await;

    assert_eq!(body["activation"], json!({ "activated": 0, "eligible": 1 }));
}

#[sqlx::test]
async fn accounts_whose_seven_days_are_not_over_wait(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE accounts SET created_at = now() - interval '2 days'").await;
    sqlx::query(
        "INSERT INTO usage_events (account_id, kind, status, at)
         SELECT id, 'dictation', 'ok', now() - interval '1 day' * d FROM accounts, generate_series(0, 2) AS d",
    )
    .execute(&pool)
    .await
    .unwrap();

    let body = stats(&api, &stats_path_over_ten_days()).await;

    assert_eq!(
        body["activation"],
        json!({ "activated": 0, "eligible": 0 }),
        "nor the admin, created today"
    );
}

#[sqlx::test]
async fn accounts_are_counted_by_where_they_came_from(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    for (email, source, detail) in [
        ("camille@example.fr", Some("google"), None),
        ("dominique@example.fr", Some("google"), None),
        ("nadia@example.fr", Some("other"), Some("Le cabinet du docteur Lemoine")),
        ("sacha@example.fr", None, None),
    ] {
        account(&api, &pool, email, "2026-11-12 10:00 Europe/Paris").await;
        sqlx::query("UPDATE accounts SET source = $2, source_detail = $3 WHERE email = $1")
            .bind(email)
            .bind(source)
            .bind(detail)
            .execute(&pool)
            .await
            .unwrap();
    }
    // Outside the period.
    account(&api, &pool, "yves@example.fr", "2026-10-30 10:00 Europe/Paris").await;
    sqlx::query("UPDATE accounts SET source = 'linkedin' WHERE email = 'yves@example.fr'")
        .execute(&pool)
        .await
        .unwrap();

    let body = stats(&api, NOVEMBER).await;

    assert_eq!(body["sources"], json!({ "google": 2, "other": 1, "unsaid": 1 }));
    assert!(!body.to_string().contains("Lemoine"), "numbers only: {body}");
}

/// Ten days up to tomorrow (UTC): the account created two days ago is in it.
fn stats_path_over_ten_days() -> String {
    let path = stats_path();
    let (start, rest) = path.split_once("from=").unwrap();
    let (from, to) = rest.split_once("&to=").unwrap();
    let from = time::Date::parse(from, time::macros::format_description!("[year]-[month]-[day]")).unwrap();
    let from = from - time::Duration::days(9);
    format!("{start}from={from}&to={to}")
}
