//! `PUT /v1/me/source`: « Comment avez-vous connu Souffle ? », kept with the account and gone with it.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::{Answer, Api};

async fn tell(api: &Api, session: Option<&str>, body: Value) -> Answer {
    api.call(Method::PUT, "/v1/me/source", session, Some(body)).await
}

async fn kept(pool: &PgPool) -> (Option<String>, Option<String>) {
    sqlx::query_as("SELECT source, source_detail FROM accounts")
        .fetch_one(pool)
        .await
        .unwrap()
}

#[sqlx::test]
async fn each_of_the_six_answers_is_kept(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    for code in ["google", "word_of_mouth", "linkedin", "article", "association", "other"] {
        let answer = tell(&api, Some(&session), json!({ "source": code })).await;
        assert_eq!(answer.status, StatusCode::NO_CONTENT, "{code}: {}", answer.body);
        assert_eq!(kept(&pool).await, (Some(code.to_owned()), None));
    }
}

#[sqlx::test]
async fn the_words_of_other_are_trimmed_and_kept(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let body = json!({ "source": "other", "detail": "  Un podcast sur la dyslexie  " });
    assert_eq!(tell(&api, Some(&session), body).await.status, StatusCode::NO_CONTENT);
    assert_eq!(
        kept(&pool).await,
        (Some("other".to_owned()), Some("Un podcast sur la dyslexie".to_owned()))
    );

    let blank = json!({ "source": "other", "detail": "   " });
    assert_eq!(tell(&api, Some(&session), blank).await.status, StatusCode::NO_CONTENT);
    assert_eq!(
        kept(&pool).await,
        (Some("other".to_owned()), None),
        "blank is no answer"
    );
}

#[sqlx::test]
async fn eighty_characters_pass_and_eighty_one_are_refused(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let eighty = "é".repeat(80);
    let body = json!({ "source": "other", "detail": eighty });
    assert_eq!(tell(&api, Some(&session), body).await.status, StatusCode::NO_CONTENT);

    let body = json!({ "source": "other", "detail": "é".repeat(81) });
    let answer = tell(&api, Some(&session), body).await;
    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    assert_eq!(answer.body["code"], "invalid_request");
    assert!(
        !answer.body.to_string().contains('é'),
        "the text is not sent back: {}",
        answer.body
    );
    assert_eq!(
        kept(&pool).await,
        (Some("other".to_owned()), Some(eighty)),
        "the refused one changes nothing"
    );
}

#[sqlx::test]
async fn an_unknown_answer_is_refused_without_being_repeated(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    for body in [
        json!({ "source": "tiktok" }),
        json!({ "source": "GOOGLE" }),
        json!({ "source": "" }),
        json!({}),
        // Words go with « Autre » only.
        json!({ "source": "google", "detail": "par une amie" }),
        json!({ "source": "other", "detail": "nul\u{0}" }),
    ] {
        let answer = tell(&api, Some(&session), body.clone()).await;
        assert_eq!(answer.status, StatusCode::BAD_REQUEST, "{body}");
        assert_eq!(answer.body["code"], "invalid_request", "{body}");
        for echoed in ["tiktok", "GOOGLE", "amie"] {
            assert!(!answer.body.to_string().contains(echoed), "{}", answer.body);
        }
    }
    assert_eq!(kept(&pool).await, (None, None));
}

#[sqlx::test]
async fn without_a_session_nothing_is_kept(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    api.sign_in("camille@example.fr").await;

    let answer = tell(&api, None, json!({ "source": "google" })).await;
    assert_eq!(answer.status, StatusCode::UNAUTHORIZED);
    assert_eq!(answer.body["code"], "signed_out");
    let stranger = "0".repeat(64);
    let answer = tell(&api, Some(&stranger), json!({ "source": "google" })).await;
    assert_eq!(answer.status, StatusCode::UNAUTHORIZED);
    assert_eq!(kept(&pool).await, (None, None));
}

#[sqlx::test]
async fn a_new_answer_replaces_the_last_and_only_for_this_account(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let other = api.sign_in("dominique@example.fr").await;
    tell(&api, Some(&other), json!({ "source": "linkedin" })).await;

    let first = json!({ "source": "other", "detail": "Un salon" });
    assert_eq!(tell(&api, Some(&session), first).await.status, StatusCode::NO_CONTENT);
    let second = json!({ "source": "google" });
    assert_eq!(tell(&api, Some(&session), second).await.status, StatusCode::NO_CONTENT);

    let rows: Vec<(String, Option<String>, Option<String>)> =
        sqlx::query_as("SELECT email, source, source_detail FROM accounts ORDER BY email")
            .fetch_all(&pool)
            .await
            .unwrap();
    assert_eq!(
        rows,
        [
            ("camille@example.fr".to_owned(), Some("google".to_owned()), None),
            ("dominique@example.fr".to_owned(), Some("linkedin".to_owned()), None),
        ]
    );
}

#[sqlx::test]
async fn it_goes_with_the_account(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let body = json!({ "source": "other", "detail": "Le cabinet du docteur Lemoine" });
    assert_eq!(tell(&api, Some(&session), body).await.status, StatusCode::NO_CONTENT);

    let deleted = api.call(Method::DELETE, "/v1/me", Some(&session), None).await;
    assert_eq!(deleted.status, StatusCode::NO_CONTENT);

    let everywhere: Vec<String> = sqlx::query_scalar(
        "SELECT to_jsonb(t)::text FROM accounts t
         UNION ALL SELECT to_jsonb(t)::text FROM trial_history t
         UNION ALL SELECT to_jsonb(t)::text FROM usage_events t",
    )
    .fetch_all(&pool)
    .await
    .unwrap();
    assert!(everywhere.iter().all(|row| !row.contains("Lemoine")), "{everywhere:?}");
}
