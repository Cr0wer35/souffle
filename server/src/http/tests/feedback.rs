//! « Votre avis »: who may send one, how much, and what the admins are told.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::{Answer, Api, count, sql, until};
use crate::feedback::record;

fn feedback(message: &str) -> Value {
    json!({ "kind": "bug", "message": message, "app_version": "0.3.0", "os_version": "27.0" })
}

async fn send(api: &Api, session: Option<&str>, body: Value) -> Answer {
    api.call(Method::POST, "/v1/feedback", session, Some(body)).await
}

fn alerts(api: &Api) -> Vec<String> {
    let sent = api.mailer.sent.lock().unwrap();
    let alerts = sent.iter().filter(|email| !email.text.contains("token="));
    alerts
        .map(|email| format!("{} {} {}", email.to, email.subject, email.text))
        .collect()
}

#[sqlx::test]
async fn a_feedback_is_kept_with_its_versions(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let answer = send(&api, Some(&session), feedback("  La majuscule disparaît dans Notes. ")).await;

    assert_eq!(answer.status, StatusCode::CREATED);
    let row: Value = sqlx::query_scalar("SELECT to_jsonb(f) FROM feedback f")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(row["kind"], "bug");
    assert_eq!(row["message"], "La majuscule disparaît dans Notes.");
    assert_eq!(row["app_version"], "0.3.0");
    assert_eq!(row["os_version"], "27.0");
    assert_eq!(row["settled_at"], Value::Null);
}

#[sqlx::test]
async fn only_a_signed_in_person_sends_one(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let stranger = "0".repeat(64);
    for session in [None, Some(stranger.as_str())] {
        assert_eq!(
            send(&api, session, feedback("Bonjour")).await.status,
            StatusCode::UNAUTHORIZED
        );
    }
    assert_eq!(count(&pool, "SELECT count(*) FROM feedback").await, 0);
}

#[sqlx::test]
async fn empty_too_long_or_unknown_is_refused(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut unknown = feedback("Bonjour");
    unknown["kind"] = json!("order");
    let refused = [feedback("   "), feedback(&"é".repeat(2001)), feedback("a\0b"), unknown];
    for body in refused {
        let answer = send(&api, Some(&session), body).await;
        assert_eq!(answer.status, StatusCode::BAD_REQUEST);
        assert_eq!(answer.body["code"], "invalid_request");
    }
    assert_eq!(
        send(&api, Some(&session), feedback(&"é".repeat(2000))).await.status,
        StatusCode::CREATED
    );
    assert_eq!(count(&pool, "SELECT count(*) FROM feedback").await, 1);
}

#[sqlx::test]
async fn ten_a_day_for_one_person_even_sent_together(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    for _ in 0..9 {
        assert_eq!(
            send(&api, Some(&session), feedback("Encore")).await.status,
            StatusCode::CREATED
        );
    }
    let mut sending = tokio::task::JoinSet::new();
    for _ in 0..8 {
        let request = api.request(Method::POST, "/v1/feedback", Some(&session), Some(feedback("Encore")));
        sending.spawn(api.send_owned(request));
    }
    let statuses = sending.join_all().await;
    let kept = statuses.iter().filter(|status| **status == StatusCode::CREATED).count();
    let refused = statuses
        .iter()
        .filter(|status| **status == StatusCode::TOO_MANY_REQUESTS)
        .count();
    assert_eq!((kept, refused), (1, 7));
    assert_eq!(count(&pool, "SELECT count(*) FROM feedback").await, 10);

    let other = api.sign_in("dominique@example.fr").await;
    assert_eq!(
        send(&api, Some(&other), feedback("Bonjour")).await.status,
        StatusCode::CREATED
    );

    sql(
        &pool,
        "UPDATE feedback SET created_at = created_at - interval '25 hours'",
    )
    .await;
    assert_eq!(
        send(&api, Some(&session), feedback("Le lendemain")).await.status,
        StatusCode::CREATED
    );
}

#[sqlx::test]
async fn the_admins_are_told_once_a_day_and_never_what_was_written(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    send(&api, Some(&session), feedback("Le docteur Lemoine")).await;
    until("the e-mail", async || !alerts(&api).is_empty()).await;
    send(&api, Some(&session), feedback("Le docteur Lemoine, encore")).await;
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;

    let alerts = alerts(&api);
    assert_eq!(alerts.len(), 1, "{alerts:?}");
    assert!(
        alerts[0].starts_with("mathis@example.fr") || alerts[0].starts_with("Mathis@Example.FR"),
        "{alerts:?}"
    );
    assert!(
        !alerts[0].contains("Lemoine") && !alerts[0].contains("camille"),
        "{alerts:?}"
    );
}

#[sqlx::test]
async fn it_goes_with_the_account_and_after_twelve_months(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let other = api.sign_in("dominique@example.fr").await;
    send(&api, Some(&session), feedback("Le mien")).await;
    send(&api, Some(&other), feedback("Ancien")).await;
    sql(
        &pool,
        "UPDATE feedback SET created_at = now() - interval '12 months 1 day' WHERE message = 'Ancien'",
    )
    .await;

    assert_eq!(record::forget_old(&pool).await.unwrap(), 1);
    assert_eq!(count(&pool, "SELECT count(*) FROM feedback").await, 1);

    api.call(Method::DELETE, "/v1/me", Some(&session), None).await;
    assert_eq!(count(&pool, "SELECT count(*) FROM feedback").await, 0);
}
