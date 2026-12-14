//! What an account that lies, leaves or comes back under another name can still cost.

use std::time::Duration;

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use tokio::io::AsyncWriteExt;

use super::{Api, count, session_body, sql, token_request, until};

fn notes(stream: bool) -> Value {
    json!({
        "model": "claude-sonnet-5-5",
        "max_tokens": 16000,
        "stream": stream,
        "messages": [{ "role": "user", "content": "bonjour" }]
    })
}

/// Asks for tokens of `purpose`, reporting each as unused at once, until one is refused. Returns how many there were,
/// each half an hour long, and why it stopped.
async fn lie_about(api: &Api, session: &str, purpose: &str) -> (u32, Value) {
    let mut granted = 0;
    loop {
        let ask = Some(token_request(purpose));
        let token = api
            .call(Method::POST, "/v1/transcription/token", Some(session), ask)
            .await;
        if token.status != StatusCode::OK {
            return (granted, token.body["code"].clone());
        }
        assert_eq!(token.body["max_seconds"], 1800);
        granted += 1;
        let report = Some(json!({ "token_id": token.body["token_id"], "seconds": 0 }));
        api.call(Method::POST, "/v1/transcription/usage", Some(session), report)
            .await;
    }
}

#[sqlx::test]
async fn an_app_that_reports_nothing_still_runs_out_of_meeting_tokens(pool: PgPool) {
    let api = Api::new(pool).await;

    for (address, purpose) in [
        ("camille@example.fr", "meeting_mic"),
        ("dominique@example.fr", "meeting_system"),
    ] {
        let session = api.sign_in(address).await;
        let (granted, refusal) = lie_about(&api, &session, purpose).await;
        assert_eq!(granted, 30, "{purpose}");
        assert_eq!(refusal, "daily_limit_reached", "{purpose}");
    }
}

#[sqlx::test]
async fn an_app_that_hangs_up_before_the_answer_is_still_counted(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(Duration::from_secs(2));
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let address = listener.local_addr().unwrap();
    let router = api.router.clone();
    tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });

    let body = notes(false).to_string();
    let head = format!(
        "POST /v1/messages HTTP/1.1\r\nhost: x\r\nx-souffle-version: 0.2.0\r\nauthorization: Bearer {session}\r\n\
         content-type: application/json\r\ncontent-length: {}\r\n\r\n",
        body.len()
    );
    let refused = "SELECT count(*) FROM usage_events WHERE status = 'rate_limited'";
    for number in 1..=5 {
        let mut connection = tokio::net::TcpStream::connect(address).await.unwrap();
        connection.write_all((head.clone() + &body).as_bytes()).await.unwrap();
        until("the call is in, or refused", async || {
            api.upstream.received().len() as i64 + count(&pool, refused).await == number
        })
        .await;
    }

    assert_eq!(api.upstream.received().len(), 2, "a call left behind keeps its slot");
    let counted = "SELECT count(*) FROM usage_events WHERE output_tokens > 0";
    until("both are counted", async || count(&pool, counted).await == 2).await;
}

#[sqlx::test]
async fn an_answer_cut_on_the_way_counts_all_it_could_have_written(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.cut_streams_after(3);

    api.call_ignoring_the_body(Method::POST, "/v1/messages", &session, notes(true))
        .await;
    until("the end of the call", async || {
        count(&pool, "SELECT count(*) FROM usage_events WHERE status <> 'running'").await == 1
    })
    .await;

    assert_eq!(
        count(&pool, "SELECT max(output_tokens)::bigint FROM usage_events").await,
        16000
    );
}

#[sqlx::test]
async fn the_aliases_of_a_mailbox_share_one_account(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    for address in [
        "camille.martin@gmail.com",
        "camillemartin+1@gmail.com",
        "Camille.Martin+2@googlemail.com",
    ] {
        api.sign_in(address).await;
    }

    assert_eq!(count(&pool, "SELECT count(*) FROM accounts").await, 1);
}

#[sqlx::test]
async fn wrong_codes_for_someone_s_address_leave_their_link_alone(pool: PgPool) {
    let api = Api::new(pool).await;
    let request = api.request_link("camille@example.fr").await;
    let (token, code) = api.last_secrets();
    let wrong = if code == "000000" { "000001" } else { "000000" };
    for _ in 0..5 {
        let guess = json!({ "request_id": request.body["request_id"], "code": wrong });
        api.call(Method::POST, "/v1/auth/session", None, Some(session_body(guess)))
            .await;
    }

    let link = api
        .call(
            Method::POST,
            "/v1/auth/session",
            None,
            Some(session_body(json!({ "token": token }))),
        )
        .await;

    assert_eq!(link.status, StatusCode::OK, "{}", link.body);
}

#[sqlx::test]
async fn refused_calls_stop_writing_rows_past_120_a_minute(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(&pool, "UPDATE accounts SET trial_ends_at = now() - interval '1 day'").await;

    for _ in 0..200 {
        api.call(Method::POST, "/v1/messages", Some(&session), Some(json!({})))
            .await;
    }

    assert_eq!(count(&pool, "SELECT count(*) FROM usage_events").await, 120);
}

#[sqlx::test]
async fn one_network_opens_ten_accounts_a_day_and_still_signs_in_to_them(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    for number in 0..10 {
        api.sign_in(&format!("compte{number}@example.fr")).await;
    }

    api.request_link("compte10@example.fr").await;
    let (token, _) = api.last_secrets();
    let proof = Some(session_body(json!({ "token": token })));
    let refused = api.call(Method::POST, "/v1/auth/session", None, proof).await;

    assert_eq!(refused.status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(refused.body["code"], "rate_limited");
    api.sign_in("compte0@example.fr").await;
    assert_eq!(count(&pool, "SELECT count(*) FROM accounts").await, 10);
}

#[sqlx::test]
async fn one_network_tries_so_many_sign_ins_an_hour(pool: PgPool) {
    let api = Api::new(pool).await;
    let guess = json!({ "request_id": uuid::Uuid::new_v4(), "code": "123456" });
    let try_it = async || {
        let body = Some(session_body(guess.clone()));
        api.call(Method::POST, "/v1/auth/session", None, body).await.body["code"].clone()
    };
    for _ in 0..60 {
        assert_eq!(try_it().await, "invalid_link");
    }

    assert_eq!(try_it().await, "rate_limited");
}
