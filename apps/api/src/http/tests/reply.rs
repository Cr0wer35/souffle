//! Answering a feedback from the back office: an e-mail to the person, kept with what they wrote.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::back_office::{ADMIN, FEEDBACK, FROM_US, browse, cookie, json_of, one_feedback};
use super::{Api, Setup, count, sql};
use crate::email::Email;

const CAMILLE: &str = "camille@example.fr";

/// What the back office sends.
async fn reply(api: &Api, cookie: &str, id: &str, body: Value) -> (StatusCode, Value) {
    let path = format!("{FEEDBACK}/{id}/reply");
    let answer = browse(api, Method::POST, &path, &[FROM_US, ("cookie", cookie)], Some(body)).await;
    (answer.status(), json_of(answer).await)
}

async fn feedback_id(pool: &PgPool) -> String {
    let id: uuid::Uuid = sqlx::query_scalar("SELECT id FROM feedback ORDER BY created_at DESC LIMIT 1")
        .fetch_one(pool)
        .await
        .unwrap();
    id.to_string()
}

/// The e-mails sent to someone other than the admins (codes and alerts go to them).
fn sent_to(api: &Api, to: &str) -> Vec<Email> {
    let sent = api.mailer.sent.lock().unwrap();
    sent.iter().filter(|email| email.to == to).cloned().collect()
}

/// The sign-in link of the person is the one e-mail they had before.
fn replies_to(api: &Api, to: &str) -> Vec<Email> {
    let all = sent_to(api, to);
    all.into_iter()
        .filter(|email| email.subject == "Votre avis sur Souffle")
        .collect()
}

async fn kept(pool: &PgPool) -> i64 {
    count(pool, "SELECT count(*) FROM feedback_replies").await
}

#[sqlx::test]
async fn a_reply_leaves_by_e_mail_and_stays_with_the_feedback(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    one_feedback(&api, CAMILLE, "<script>alert(1)</script>\nEt la ligne d’après").await;
    let cookie = cookie(&api).await;
    let id = feedback_id(&pool).await;

    let (status, answer) = reply(
        &api,
        &cookie,
        &id,
        json!({ "body": "  Bonjour,\n\nC’est corrigé.\n\nMathis  " }),
    )
    .await;

    assert_eq!(status, StatusCode::CREATED, "{answer}");
    assert_eq!(answer["body"], "Bonjour,\n\nC’est corrigé.\n\nMathis", "trimmed");
    assert!(answer["id"].is_string() && answer["sent_at"].is_string(), "{answer}");
    let sent = replies_to(&api, CAMILLE);
    assert_eq!(sent.len(), 1);
    let email = &sent[0];
    assert!(
        email.text.starts_with("Bonjour,\n\nC’est corrigé.\n\nMathis\n"),
        "{}",
        email.text
    );
    assert!(
        email
            .text
            .contains("> <script>alert(1)</script>\n> Et la ligne d’après"),
        "{}",
        email.text
    );
    assert!(
        email.html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"),
        "{}",
        email.html
    );
    assert!(
        !email.html.contains("<script"),
        "what people wrote is text: {}",
        email.html
    );
    assert_eq!(kept(&pool).await, 1);
    let by: String = sqlx::query_scalar("SELECT sent_by FROM feedback_replies")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(by, ADMIN);

    let (status, _) = reply(&api, &cookie, &id, json!({ "body": "Et une seconde fois." })).await;
    assert_eq!(status, StatusCode::CREATED);
    let list = super::back_office::read(&api, FEEDBACK, &cookie).await;
    let replies = &list["feedback"][0]["replies"];
    assert_eq!(replies.as_array().unwrap().len(), 2, "{list}");
    assert_eq!(
        replies[0]["body"], "Bonjour,\n\nC’est corrigé.\n\nMathis",
        "oldest first"
    );
    assert_eq!(replies[1]["body"], "Et une seconde fois.");
    assert!(replies[0]["sent_at"].is_string());
    assert_eq!(
        list["feedback"][0]["settled_at"],
        Value::Null,
        "answering settles nothing"
    );
}

#[sqlx::test]
async fn an_empty_or_endless_reply_is_refused(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    one_feedback(&api, CAMILLE, "Bonjour").await;
    let cookie = cookie(&api).await;
    let id = feedback_id(&pool).await;

    for body in [
        json!({ "body": "" }),
        json!({ "body": " \n\t " }),
        json!({ "body": "a".repeat(5_001) }),
        json!({}),
        json!({ "body": 12 }),
    ] {
        let (status, answer) = reply(&api, &cookie, &id, body.clone()).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
        assert_eq!(answer["code"], "invalid_request", "{body}");
    }
    let (status, _) = reply(&api, &cookie, &id, json!({ "body": "é".repeat(5_000) })).await;
    assert_eq!(status, StatusCode::CREATED, "5 000 characters, not bytes");
    assert_eq!(replies_to(&api, CAMILLE).len(), 1);
    assert_eq!(kept(&pool).await, 1);
}

#[sqlx::test]
async fn an_unknown_feedback_is_not_found(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let cookie = cookie(&api).await;

    let (status, answer) = reply(
        &api,
        &cookie,
        &uuid::Uuid::new_v4().to_string(),
        json!({ "body": "Bonjour" }),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND, "{answer}");
    assert_eq!(answer["code"], "not_found");
    let (status, _) = reply(&api, &cookie, "not-an-id", json!({ "body": "Bonjour" })).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(kept(&pool).await, 0);
}

#[sqlx::test]
async fn without_an_account_there_is_nobody_to_answer(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let anonymous = json!({ "kind": "idea", "message": "Sans compte", "app_version": "0.3.0", "os_version": "27.0" });
    assert_eq!(
        api.call(Method::POST, "/v1/feedback", None, Some(anonymous))
            .await
            .status,
        StatusCode::CREATED
    );
    let cookie = cookie(&api).await;
    let id = feedback_id(&pool).await;
    let before = api
        .mailer
        .sent
        .lock()
        .unwrap()
        .iter()
        .filter(|email| email.to != ADMIN)
        .count();

    let (status, answer) = reply(&api, &cookie, &id, json!({ "body": "Bonjour" })).await;

    assert_eq!(status, StatusCode::CONFLICT, "{answer}");
    assert_eq!(answer["code"], "no_address");
    let after = api
        .mailer
        .sent
        .lock()
        .unwrap()
        .iter()
        .filter(|email| email.to != ADMIN)
        .count();
    assert_eq!(after, before, "no e-mail");
    assert_eq!(kept(&pool).await, 0);
}

#[sqlx::test]
async fn only_an_admin_in_the_back_office_answers(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    one_feedback(&api, CAMILLE, "Bonjour").await;
    let cookie = cookie(&api).await;
    let app_session = api.sign_in(ADMIN).await;
    let id = feedback_id(&pool).await;
    let path = format!("{FEEDBACK}/{id}/reply");
    let body = Some(json!({ "body": "Bonjour" }));
    let bearer = format!("Bearer {app_session}");
    let ours = ("cookie", cookie.as_str());

    let refused: [(&[(&str, &str)], StatusCode); 4] = [
        (&[FROM_US], StatusCode::UNAUTHORIZED),
        (&[FROM_US, ("authorization", &bearer)], StatusCode::UNAUTHORIZED),
        (&[ours], StatusCode::FORBIDDEN),
        (&[ours, ("origin", "https://evil.test")], StatusCode::FORBIDDEN),
    ];
    for (headers, expected) in refused {
        let answer = browse(&api, Method::POST, &path, headers, body.clone()).await;
        assert_eq!(answer.status(), expected, "{headers:?}");
    }
    let without = Setup {
        admins: "nadia@example.fr",
        ..Setup::default()
    };
    let other = Api::with(pool.clone(), without).await;
    let answer = browse(&other, Method::POST, &path, &[FROM_US, ours], body).await;
    assert_eq!(answer.status(), StatusCode::FORBIDDEN, "off the list");

    assert!(replies_to(&api, CAMILLE).is_empty() && replies_to(&other, CAMILLE).is_empty());
    assert_eq!(kept(&pool).await, 0);
}

#[sqlx::test]
async fn a_mail_that_does_not_leave_keeps_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    one_feedback(&api, CAMILLE, "Bonjour").await;
    let cookie = cookie(&api).await;
    let id = feedback_id(&pool).await;
    api.mailer.down.store(true, std::sync::atomic::Ordering::Relaxed);

    let (status, answer) = reply(&api, &cookie, &id, json!({ "body": "Bonjour" })).await;

    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE, "{answer}");
    assert_eq!(answer["code"], "upstream_unavailable");
    assert_eq!(kept(&pool).await, 0);
    let list = super::back_office::read(&api, FEEDBACK, &cookie).await;
    assert_eq!(list["feedback"][0]["replies"], json!([]));
}

#[sqlx::test]
async fn no_mail_left_today_sends_and_keeps_nothing(pool: PgPool) {
    let mut setup = Setup::default();
    // The link of the person and the code of the admin.
    setup.caps.mails_per_day = 2;
    let api = Api::with(pool.clone(), setup).await;
    one_feedback(&api, CAMILLE, "Bonjour").await;
    let cookie = cookie(&api).await;
    let id = feedback_id(&pool).await;

    let (status, answer) = reply(&api, &cookie, &id, json!({ "body": "Bonjour" })).await;

    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS, "{answer}");
    assert!(replies_to(&api, CAMILLE).is_empty());
    assert_eq!(kept(&pool).await, 0);
}

/// A reported dictation is never quoted in an answer: what was said stays in the back office.
#[sqlx::test]
async fn a_reported_dictation_is_never_quoted(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in(CAMILLE).await;
    let report = json!({ "kind": "dictation", "heard": "rendez-vous chez Lemoine", "written": "rendez-vous chez le moine",
                         "expected": "chez Lemoine, mon médecin", "app_version": "0.3.0", "os_version": "27.0" });
    assert_eq!(
        api.call(Method::POST, "/v1/feedback", Some(&session), Some(report))
            .await
            .status,
        StatusCode::CREATED
    );
    let cookie = cookie(&api).await;
    let id = feedback_id(&pool).await;

    let (status, _) = reply(&api, &cookie, &id, json!({ "body": "Merci, c’est noté." })).await;

    assert_eq!(status, StatusCode::CREATED);
    let email = replies_to(&api, CAMILLE).pop().unwrap();
    for said in ["Lemoine", "moine", "médecin"] {
        assert!(!email.text.contains(said), "{said:?} in {}", email.text);
        assert!(!email.html.contains(said), "{said:?} in {}", email.html);
    }
    assert!(email.text.starts_with("Merci, c’est noté."));
}

#[sqlx::test]
async fn replies_go_with_their_feedback(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    one_feedback(&api, CAMILLE, "Le premier").await;
    let cookie = cookie(&api).await;
    let first = feedback_id(&pool).await;
    assert_eq!(
        reply(&api, &cookie, &first, json!({ "body": "Merci" })).await.0,
        StatusCode::CREATED
    );
    one_feedback(&api, "dominique@example.fr", "Le second").await;
    let second = feedback_id(&pool).await;
    assert_eq!(
        reply(&api, &cookie, &second, json!({ "body": "Merci" })).await.0,
        StatusCode::CREATED
    );
    assert_eq!(kept(&pool).await, 2);

    sql(
        &pool,
        "UPDATE feedback SET created_at = now() - interval '13 months' WHERE message = 'Le premier'",
    )
    .await;
    assert_eq!(crate::feedback::record::forget_old(&pool).await.unwrap(), 1);
    assert_eq!(kept(&pool).await, 1, "after 12 months, with the feedback");

    sql(&pool, "DELETE FROM accounts WHERE email = 'dominique@example.fr'").await;
    assert_eq!(kept(&pool).await, 0, "with the account");
}

#[sqlx::test]
async fn answers_to_a_reply_go_to_a_human_when_one_is_set(pool: PgPool) {
    let with = Setup {
        reply_to: Some("bonjour@souffle.test"),
        ..Setup::default()
    };
    let api = Api::with(pool.clone(), with).await;
    one_feedback(&api, CAMILLE, "Bonjour").await;
    let cookie = cookie(&api).await;
    let id = feedback_id(&pool).await;
    assert_eq!(
        reply(&api, &cookie, &id, json!({ "body": "Merci" })).await.0,
        StatusCode::CREATED
    );
    let email = replies_to(&api, CAMILLE).pop().unwrap();
    assert_eq!(email.reply_to.as_deref(), Some("bonjour@souffle.test"));
    assert_eq!(
        sent_to(&api, CAMILLE)[0].reply_to,
        None,
        "only on a reply: not on the sign-in link"
    );

    let api = Api::new(pool.clone()).await;
    let cookie = super::back_office::cookie(&api).await;
    assert_eq!(
        reply(&api, &cookie, &id, json!({ "body": "Merci" })).await.0,
        StatusCode::CREATED
    );
    assert_eq!(replies_to(&api, CAMILLE).pop().unwrap().reply_to, None, "unset: none");
}
