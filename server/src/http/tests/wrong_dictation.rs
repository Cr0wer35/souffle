//! « Cette dictée est fausse »: the one time dictated text is kept, and for how long.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::back_office::{FEEDBACK, cookie, post, read};
use super::{Answer, Api, count, sql};
use crate::feedback::record;

/// One word of each text, to look for anywhere in the row.
const WORDS: [&str; 3] = ["Maëlle", "écrite", "corrigée"];

fn report() -> Value {
    json!({
        "kind": "dictation", "heard": "on se voit chez Maëlle", "written": "Version écrite.", "expected": "Version corrigée.",
        "app_version": "0.3.0", "os_version": "27.0"
    })
}

async fn send(api: &Api, session: &str, body: Value) -> Answer {
    api.call(Method::POST, "/v1/feedback", Some(session), Some(body)).await
}

async fn words_kept(pool: &PgPool) -> Vec<&'static str> {
    let rows: Vec<String> = sqlx::query_scalar("SELECT to_jsonb(f)::text FROM feedback f")
        .fetch_all(pool)
        .await
        .unwrap();
    WORDS
        .into_iter()
        .filter(|word| rows.iter().any(|row| row.contains(word)))
        .collect()
}

#[sqlx::test]
async fn the_texts_are_read_then_gone_once_settled(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    assert_eq!(send(&api, &session, report()).await.status, StatusCode::CREATED);
    let cookie = cookie(&api).await;

    let list = read(&api, FEEDBACK, &cookie).await;
    let received = &list["feedback"][0];
    assert_eq!(received["kind"], "dictation");
    assert_eq!(received["heard"], "on se voit chez Maëlle");
    assert_eq!(received["written"], "Version écrite.");
    assert_eq!(received["message"], "Version corrigée.");

    let settle = format!("{FEEDBACK}/{}/settle", received["id"].as_str().unwrap());
    assert_eq!(post(&api, &settle, &cookie).await, StatusCode::NO_CONTENT);

    assert_eq!(words_kept(&pool).await, Vec::<&str>::new());
    assert_eq!(
        read(&api, FEEDBACK, &cookie).await["feedback"][0]["written"],
        Value::Null
    );
}

#[sqlx::test]
async fn the_texts_are_gone_after_thirty_days_even_unread(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    send(&api, &session, report()).await;
    let bug = json!({ "kind": "bug", "message": "Un bug", "app_version": "0.3.0", "os_version": "27.0" });
    send(&api, &session, bug).await;
    sql(&pool, "UPDATE feedback SET created_at = now() - interval '28 days'").await;
    assert_eq!(record::forget_dictations(&pool).await.unwrap(), 0);
    assert_eq!(words_kept(&pool).await, WORDS);

    // Le ménage passe une fois par jour : effacer dès 29 jours pour ne jamais dépasser 30.
    sql(
        &pool,
        "UPDATE feedback SET created_at = now() - interval '29 days 1 minute'",
    )
    .await;
    assert_eq!(record::forget_dictations(&pool).await.unwrap(), 1);

    assert_eq!(words_kept(&pool).await, Vec::<&str>::new());
    assert_eq!(
        count(&pool, "SELECT count(*) FROM feedback WHERE message = 'Un bug'").await,
        1
    );
    let cookie = cookie(&api).await;
    assert_eq!(
        read(&api, FEEDBACK, &cookie).await["waiting"],
        1,
        "nothing is left to read in it"
    );
}

#[sqlx::test]
async fn it_needs_what_was_written_and_no_more(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let mut short = report();
    let fields = short.as_object_mut().unwrap();
    fields.remove("heard");
    fields.remove("expected");
    assert_eq!(send(&api, &session, short).await.status, StatusCode::CREATED);

    let mut empty = report();
    empty.as_object_mut().unwrap().remove("written");
    let mut long = report();
    long["heard"] = json!("é".repeat(record::DICTATION_MAX + 1));
    for body in [empty, long] {
        assert_eq!(send(&api, &session, body).await.status, StatusCode::BAD_REQUEST);
    }
    // Sous un autre type, un texte dicté ne serait jamais effacé : il n'est pas gardé.
    let mut bug = report();
    bug["kind"] = json!("bug");
    bug["message"] = json!("Un bug");
    assert_eq!(send(&api, &session, bug).await.status, StatusCode::CREATED);
    let kept = "SELECT count(*) FROM feedback WHERE kind = 'bug' AND (heard IS NOT NULL OR written IS NOT NULL)";
    assert_eq!(count(&pool, kept).await, 0);
}
