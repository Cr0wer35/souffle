//! The progress of an account: one total, added up from the batches of its Macs, each counted once.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use super::{Answer, Api, count, sql};
use crate::progress::record;
use crate::progress::shape::DAY_FORMAT;

const PROGRESS: &str = "/v1/me/progress";
const BATCHES: &str = "/v1/me/progress/batches";
const APP: &str = "a3f1c0de9b8e7d6c5b4a39281706f5e4d3c2b1a09f8e7d6c5b4a392817065f4e";

fn day(ago: i64) -> String {
    let day = OffsetDateTime::now_utc().date() - Duration::days(ago);
    day.format(DAY_FORMAT).unwrap()
}

/// 100 words in 4 dictations, yesterday and today, in mail, in one app, with the first badge.
fn batch(epoch: i64) -> Value {
    json!({
        "id": Uuid::new_v4(),
        "epoch": epoch,
        "words": 100,
        "dictations": 4,
        "days": { day(1): [60, 3], day(0): [40, 1] },
        "styles": { "mail": [100, 4] },
        "apps": [APP],
        "badges": { "first-breath": "2026-12-17T09:30:00Z" },
    })
}

async fn total(api: &Api, session: &str) -> Value {
    let answer = api.call(Method::GET, PROGRESS, Some(session), None).await;
    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    answer.body
}

async fn send(api: &Api, session: &str, batch: &Value) -> Answer {
    api.call(Method::POST, BATCHES, Some(session), Some(batch.clone()))
        .await
}

async fn reset(api: &Api, session: &str, epoch: i64) -> Answer {
    api.call(Method::DELETE, PROGRESS, Some(session), Some(json!({ "epoch": epoch })))
        .await
}

#[sqlx::test]
async fn a_new_account_starts_from_zero_with_its_salt(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let first = total(&api, &session).await;

    let account: String = sqlx::query_scalar("SELECT id::text FROM accounts")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(first["account"], account);
    assert_eq!(first["epoch"], 0);
    assert_eq!(first["words"], 0);
    assert_eq!(first["days"], json!({}));
    assert_eq!(first["older_days"], json!([]));
    assert_eq!(first["apps"], 0);
    let salt = first["salt"].as_str().unwrap();
    assert_eq!(salt.len(), 44, "32 bytes in base64: {salt}");
    assert_eq!(total(&api, &session).await["salt"], salt, "drawn once");
}

#[sqlx::test]
async fn a_batch_adds_to_the_total(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let answer = send(&api, &session, &batch(0)).await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(answer.body, total(&api, &session).await);
    assert_eq!(answer.body["words"], 100);
    assert_eq!(answer.body["dictations"], 4);
    assert_eq!(answer.body["days"], json!({ day(1): [60, 3], day(0): [40, 1] }));
    assert_eq!(answer.body["styles"], json!({ "mail": [100, 4] }));
    assert_eq!(answer.body["apps"], 1);
    assert_eq!(answer.body["badges"], json!({ "first-breath": "2026-12-17T09:30:00Z" }));
}

#[sqlx::test]
async fn a_batch_sent_twice_counts_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let once = batch(0);

    let first = send(&api, &session, &once).await;
    let again = send(&api, &session, &once).await;

    assert_eq!(again.status, StatusCode::OK);
    assert_eq!(again.body, first.body);
    assert_eq!(again.body["words"], 100);
}

#[sqlx::test]
async fn two_macs_add_up(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let one_mac = api.sign_in("camille@example.fr").await;
    let other_mac = api.sign_in("camille@example.fr").await;
    let mut other = batch(0);
    other["apps"] = json!([APP, "f".repeat(64)]);
    other["styles"] = json!({ "mail": [10, 1], "message": [90, 3] });

    send(&api, &one_mac, &batch(0)).await;
    let both = send(&api, &other_mac, &other).await;

    assert_eq!(both.body["words"], 200);
    assert_eq!(both.body["dictations"], 8);
    assert_eq!(both.body["days"][day(0)], json!([80, 2]));
    assert_eq!(both.body["styles"], json!({ "mail": [110, 5], "message": [90, 3] }));
    assert_eq!(both.body["apps"], 2, "the same app on both Macs counts once");
    assert_eq!(total(&api, &one_mac).await, both.body);
}

#[sqlx::test]
async fn an_account_never_reads_adds_to_nor_erases_another(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let camille = api.sign_in("camille@example.fr").await;
    let dominique = api.sign_in("dominique@example.fr").await;
    let shared = batch(0);
    send(&api, &camille, &shared).await;

    let theirs = total(&api, &dominique).await;
    assert_eq!(theirs["words"], 0);
    assert_ne!(
        theirs["salt"],
        total(&api, &camille).await["salt"],
        "a salt per account"
    );
    let sent = send(&api, &dominique, &shared).await;
    assert_eq!(
        sent.body["words"], 100,
        "the same id from another account is its own batch"
    );
    assert_eq!(reset(&api, &dominique, 0).await.status, StatusCode::OK);

    let mine = total(&api, &camille).await;
    assert_eq!(mine["words"], 100);
    assert_eq!(mine["epoch"], 0);
    assert_eq!(mine["apps"], 1);
}

#[sqlx::test]
async fn a_badge_keeps_its_first_date(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let earned = |date: &str| {
        let mut batch = batch(0);
        batch["badges"] = json!({ "first-breath": date });
        batch
    };

    send(&api, &session, &earned("2026-12-10T08:00:00Z")).await;
    send(&api, &session, &earned("2026-12-17T08:00:00Z")).await;
    let earlier_mac = send(&api, &session, &earned("2026-12-05T08:00:00+01:00")).await;

    assert_eq!(earlier_mac.body["badges"]["first-breath"], "2026-12-05T07:00:00Z");
}

#[sqlx::test]
async fn a_batch_of_an_older_epoch_is_refused_with_the_new_one(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let one_mac = api.sign_in("camille@example.fr").await;
    let other_mac = api.sign_in("camille@example.fr").await;
    send(&api, &one_mac, &batch(0)).await;

    let reset = reset(&api, &other_mac, 0).await;
    assert_eq!(reset.status, StatusCode::OK, "{}", reset.body);
    assert_eq!(reset.body, json!({ "epoch": 1 }));
    let late = send(&api, &one_mac, &batch(0)).await;

    assert_eq!(late.status, StatusCode::CONFLICT);
    assert_eq!(late.body["code"], "progress_reset");
    assert_eq!(late.body["epoch"], 1);
    let after = total(&api, &one_mac).await;
    assert_eq!(after["words"], 0);
    assert_eq!(after["days"], json!({}));
    assert_eq!(after["styles"], json!({}));
    assert_eq!(after["apps"], 0);
    assert_eq!(after["badges"], json!({}));
    assert_eq!(count(&pool, "SELECT count(*) FROM progress_batches").await, 0);
    assert_eq!(
        send(&api, &one_mac, &batch(1)).await.body["words"],
        100,
        "the new epoch counts"
    );
}

#[sqlx::test]
async fn a_reset_sent_again_erases_nothing_more(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let one_mac = api.sign_in("camille@example.fr").await;
    let other_mac = api.sign_in("camille@example.fr").await;
    reset(&api, &one_mac, 0).await;
    send(&api, &one_mac, &batch(1)).await;

    // La réponse s'est perdue, ou l'autre Mac remet à zéro hors ligne avant de savoir.
    let late = reset(&api, &other_mac, 0).await;

    assert_eq!(late.status, StatusCode::OK);
    assert_eq!(late.body, json!({ "epoch": 1 }));
    assert_eq!(total(&api, &one_mac).await["words"], 100);
}

#[sqlx::test]
async fn days_before_the_last_371_come_back_as_runs(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut old = batch(0);
    old["days"] = json!({
        day(400): [0, 0], day(399): [0, 0], day(398): [0, 0], day(380): [5, 1], day(371): [1, 1], day(370): [2, 1],
    });

    let answer = send(&api, &session, &old).await;

    assert_eq!(
        answer.body["older_days"],
        json!([[day(400), 3], [day(380), 1], [day(371), 1]])
    );
    assert_eq!(answer.body["days"], json!({ day(370): [2, 1] }));
}

#[sqlx::test]
async fn a_batch_that_breaks_a_rule_writes_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut wrong = batch(0);
    wrong["apps"] = json!(["Mail"]);

    let answer = send(&api, &session, &wrong).await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    assert_eq!(answer.body["code"], "invalid_request");
    assert_eq!(count(&pool, "SELECT count(*) FROM progress_batches").await, 0);
    assert_eq!(count(&pool, "SELECT count(*) FROM progress_days").await, 0);
}

#[sqlx::test]
async fn an_account_holds_at_most_1000_apps_and_the_rest_of_a_batch_still_counts(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    total(&api, &session).await;
    sql(
        &pool,
        "INSERT INTO progress_apps (account_id, hash) SELECT account_id, lpad(to_hex(n), 64, '0')
         FROM progress_accounts, generate_series(1, 1000) AS n",
    )
    .await;

    let one_more = send(&api, &session, &batch(0)).await;

    assert_eq!(one_more.status, StatusCode::OK, "{}", one_more.body);
    assert_eq!(
        count(&pool, "SELECT count(*) FROM progress_apps").await,
        1000,
        "the new app is left out"
    );
    assert_ne!(total(&api, &session).await["words"], 0, "the rest of the batch counts");
    let mut known = batch(0);
    known["apps"] = json!([format!("{:064x}", 1)]);
    assert_eq!(
        send(&api, &session, &known).await.status,
        StatusCode::OK,
        "an app it holds"
    );
}

#[sqlx::test]
async fn without_a_session_nothing_is_read_or_written(pool: PgPool) {
    let api = Api::new(pool.clone()).await;

    for (method, path, body) in [
        (Method::GET, PROGRESS, None),
        (Method::POST, BATCHES, Some(batch(0))),
        (Method::DELETE, PROGRESS, Some(json!({ "epoch": 0 }))),
    ] {
        let answer = api.call(method, path, None, body).await;
        assert_eq!(answer.status, StatusCode::UNAUTHORIZED, "{path}");
        assert_eq!(answer.body["code"], "signed_out");
    }
}

#[sqlx::test]
async fn a_body_over_64_kb_is_refused(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut big = batch(0);
    big["apps"] = json!(vec![APP; 1000]);

    let answer = send(&api, &session, &big).await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    let message = answer.body["message"].as_str().unwrap();
    assert!(message.contains("length limit"), "{message}");
    assert_eq!(count(&pool, "SELECT count(*) FROM progress_batches").await, 0);
}

#[sqlx::test]
async fn batch_ids_are_forgotten_after_90_days(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    send(&api, &session, &batch(0)).await;
    send(&api, &session, &batch(0)).await;
    sql(
        &pool,
        "UPDATE progress_batches SET received_at = now() - interval '90 days'
         WHERE id = (SELECT id FROM progress_batches LIMIT 1)",
    )
    .await;

    assert_eq!(record::forget_old_batches(&pool).await.unwrap(), 1);

    assert_eq!(count(&pool, "SELECT count(*) FROM progress_batches").await, 1);
    assert_eq!(total(&api, &session).await["words"], 200, "the total stays");
}
