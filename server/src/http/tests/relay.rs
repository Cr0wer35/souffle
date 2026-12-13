//! The relay through the router, against the fake provider: what is accepted, what leaves, what is recorded.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::upstream::{ANTHROPIC_KEY, ELEVENLABS_KEY, MINTED_TOKEN, messages_answer};
use super::{Api, token_request};

/// Words that must never reach a log or a usage row.
const DICTATED: &str = "rendez-vous chez le docteur Lemoine mardi";

fn haiku_body() -> Value {
    json!({
        "model": "claude-haiku-5-5",
        "max_tokens": 1024,
        "output_config": { "effort": "low" },
        "system": "Mets en forme la dictée.",
        "messages": [{ "role": "user", "content": DICTATED }],
        "thinking": { "type": "disabled" }
    })
}

async fn usage_rows(pool: &PgPool) -> Vec<Value> {
    sqlx::query_scalar("SELECT to_jsonb(u) FROM usage_events u ORDER BY at")
        .fetch_all(pool)
        .await
        .unwrap()
}

async fn account_id(pool: &PgPool) -> String {
    let id: uuid::Uuid = sqlx::query_scalar("SELECT id FROM accounts")
        .fetch_one(pool)
        .await
        .unwrap();
    id.to_string()
}

#[sqlx::test]
async fn minting_a_token_needs_a_session(pool: PgPool) {
    let api = Api::new(pool).await;

    let answer = api
        .call(
            Method::POST,
            "/v1/transcription/token",
            None,
            Some(token_request("dictation")),
        )
        .await;

    assert_eq!(answer.status, StatusCode::UNAUTHORIZED);
    assert_eq!(answer.body["code"], "signed_out");
    assert!(api.upstream.received().is_empty());
}

#[sqlx::test]
async fn a_dictation_token_is_minted_with_our_key_and_a_600_second_cap(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let body = token_request("dictation");
    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), Some(body))
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(answer.body["token"], MINTED_TOKEN);
    assert_eq!(answer.body["max_seconds"], 600);
    assert!(answer.body["expires_at"].is_string());
    let sent = &api.upstream.received()[0];
    assert_eq!(
        sent.path_and_query,
        "/v1/single-use-token/realtime_scribe?max_session_duration_seconds=600"
    );
    assert_eq!(sent.headers["xi-api-key"], ELEVENLABS_KEY);
    assert!(
        sent.headers.get("authorization").is_none(),
        "the app's session never leaves"
    );
    let rows = usage_rows(&pool).await;
    assert_eq!(rows[0]["id"], answer.body["token_id"]);
    assert_eq!(rows[0]["kind"], "dictation");
    assert_eq!(rows[0]["seconds_allowed"], 600);
}

#[sqlx::test]
async fn a_meeting_token_outlasts_a_meeting(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    // Sans limite du jour (plan friend), seul le plafond de 4 h de la socket compte ; un essai est plafonné à
    // ce qui reste de ses 3 h (`http::tests::quota`).
    sqlx::query("UPDATE accounts SET plan = 'friend'")
        .execute(&pool)
        .await
        .unwrap();

    let body = token_request("meeting_system");
    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), Some(body))
        .await;

    assert_eq!(answer.body["max_seconds"], 4 * 3600);
    assert!(
        api.upstream.received()[0]
            .path_and_query
            .ends_with("max_session_duration_seconds=14400")
    );
}

#[sqlx::test]
async fn reported_seconds_are_capped_and_counted_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let token = api
        .call(
            Method::POST,
            "/v1/transcription/token",
            Some(&session),
            Some(token_request("dictation")),
        )
        .await;
    let token_id = token.body["token_id"].clone();

    let report = |seconds: f64| json!({ "token_id": token_id, "seconds": seconds });
    let first = api
        .call(
            Method::POST,
            "/v1/transcription/usage",
            Some(&session),
            Some(report(900.0)),
        )
        .await;
    let second = api
        .call(
            Method::POST,
            "/v1/transcription/usage",
            Some(&session),
            Some(report(12.0)),
        )
        .await;

    assert_eq!(first.status, StatusCode::NO_CONTENT);
    assert_eq!(second.status, StatusCode::NO_CONTENT);
    assert_eq!(usage_rows(&pool).await[0]["seconds_reported"], 600);
}

#[sqlx::test]
async fn a_token_whose_answer_was_lost_is_given_back_by_its_id(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    let lost = token_request("meeting_mic");
    api.call(
        Method::POST,
        "/v1/transcription/token",
        Some(&session),
        Some(lost.clone()),
    )
    .await;

    let report = json!({ "token_id": lost["token_id"], "seconds": 0 });
    let reported = api
        .call(Method::POST, "/v1/transcription/usage", Some(&session), Some(report))
        .await;
    let next = api
        .call(
            Method::POST,
            "/v1/transcription/token",
            Some(&session),
            Some(token_request("meeting_mic")),
        )
        .await;

    assert_eq!(reported.status, StatusCode::NO_CONTENT, "{}", reported.body);
    assert_eq!(next.status, StatusCode::OK, "{}", next.body);
}

#[sqlx::test]
async fn an_id_already_used_is_refused_and_its_row_left_alone(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let owner = api.sign_in("camille@example.fr").await;
    let other = api.sign_in("dominique@example.fr").await;
    let request = token_request("dictation");
    api.call(
        Method::POST,
        "/v1/transcription/token",
        Some(&owner),
        Some(request.clone()),
    )
    .await;
    let before = usage_rows(&pool).await;

    for session in [&owner, &other] {
        let answer = api
            .call(
                Method::POST,
                "/v1/transcription/token",
                Some(session),
                Some(request.clone()),
            )
            .await;
        assert_eq!(answer.status, StatusCode::BAD_REQUEST);
        assert_eq!(answer.body["code"], "invalid_request");
    }

    assert_eq!(usage_rows(&pool).await, before);
    assert_eq!(api.upstream.received().len(), 1, "no second token at ElevenLabs");
}

#[sqlx::test]
async fn a_report_for_someone_else_s_token_is_refused(pool: PgPool) {
    let api = Api::new(pool).await;
    let owner = api.sign_in("camille@example.fr").await;
    let other = api.sign_in("dominique@example.fr").await;
    let token = api
        .call(
            Method::POST,
            "/v1/transcription/token",
            Some(&owner),
            Some(token_request("dictation")),
        )
        .await;

    let report = json!({ "token_id": token.body["token_id"], "seconds": 3.5 });
    let answer = api
        .call(Method::POST, "/v1/transcription/usage", Some(&other), Some(report))
        .await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    assert_eq!(answer.body["code"], "invalid_request");
}

#[sqlx::test]
async fn messages_leave_filtered_with_our_key_and_an_opaque_user_id(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut body = haiku_body();
    body["metadata"] = json!({ "user_id": "camille@example.fr" });
    let headers = [("x-api-key", "a-key-the-app-should-not-send")];

    let answer = api
        .call_with_headers(Method::POST, "/v1/messages", Some(&session), &headers, Some(body))
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(answer.body, messages_answer("claude-haiku-5-5", "Texte mis en forme."));
    let sent = &api.upstream.received()[0];
    assert_eq!(sent.path_and_query, "/v1/messages");
    assert_eq!(sent.headers["x-api-key"], ANTHROPIC_KEY);
    assert_eq!(sent.headers["anthropic-version"], "2026-10-21");
    assert!(sent.headers.get("anthropic-beta").is_none());
    assert!(sent.headers.get("authorization").is_none());
    let mut expected = haiku_body();
    expected["metadata"] = json!({ "user_id": account_id(&pool).await });
    assert_eq!(sent.body, expected);
}

#[sqlx::test]
async fn opus_keeps_its_fallback_and_the_answering_model_is_recorded(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream
        .reply_with(StatusCode::OK, messages_answer("claude-haiku-5-5", "Repli."));
    let body = json!({
        "model": "claude-opus-5-5",
        "max_tokens": 16000,
        "system": "Rédige les notes.",
        "messages": [{ "role": "user", "content": DICTATED }],
        "output_config": { "effort": "medium", "format": { "type": "json_schema", "schema": { "type": "object" } } },
        "fallbacks": "default"
    });
    let headers = [("anthropic-beta", "server-side-fallback-2026-07-01")];

    let answer = api
        .call_with_headers(Method::POST, "/v1/messages", Some(&session), &headers, Some(body))
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(
        api.upstream.received()[0].headers["anthropic-beta"],
        "server-side-fallback-2026-07-01"
    );
    let row = &usage_rows(&pool).await[0];
    assert_eq!(row["model"], "claude-haiku-5-5");
    assert_eq!(row["input_tokens"], 120);
    assert_eq!(row["output_tokens"], 34);
    assert_eq!(row["status"], "ok");
}

#[sqlx::test]
async fn usage_rows_hold_no_text(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream
        .reply_with(StatusCode::OK, messages_answer("claude-haiku-5-5", DICTATED));

    api.call(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()))
        .await;
    api.call(
        Method::POST,
        "/v1/transcription/token",
        Some(&session),
        Some(token_request("dictation")),
    )
    .await;

    let rows = usage_rows(&pool).await;
    assert_eq!(rows.len(), 2);
    for row in rows {
        let row = row.to_string();
        assert!(
            !row.contains("Lemoine") && !row.contains("Mets en forme") && !row.contains("camille"),
            "{row}"
        );
    }
}

#[sqlx::test]
async fn a_refused_body_never_leaves(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut body = haiku_body();
    body["tools"] = json!([{ "name": "web_search", "type": "web_search_20250305" }]);

    let answer = api.call(Method::POST, "/v1/messages", Some(&session), Some(body)).await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    assert_eq!(answer.body["code"], "invalid_request");
    assert!(api.upstream.received().is_empty());
    assert_eq!(usage_rows(&pool).await[0]["status"], "invalid_request");
}

#[sqlx::test]
async fn upstream_failures_become_our_codes_without_their_body(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    let cases = [
        (
            StatusCode::TOO_MANY_REQUESTS,
            "upstream_unavailable",
            StatusCode::SERVICE_UNAVAILABLE,
        ),
        (
            StatusCode::INTERNAL_SERVER_ERROR,
            "upstream_unavailable",
            StatusCode::SERVICE_UNAVAILABLE,
        ),
        (
            StatusCode::UNAUTHORIZED,
            "upstream_unavailable",
            StatusCode::SERVICE_UNAVAILABLE,
        ),
        (StatusCode::BAD_REQUEST, "invalid_request", StatusCode::BAD_REQUEST),
    ];

    for (upstream_status, code, status) in cases {
        api.upstream.reply_with(
            upstream_status,
            json!({ "error": { "message": "upstream secret detail" } }),
        );
        let answer = api
            .call(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()))
            .await;
        assert_eq!(answer.status, status, "{upstream_status}");
        assert_eq!(answer.body["code"], code, "{upstream_status}");
        assert!(
            !String::from_utf8(answer.raw)
                .unwrap()
                .contains("upstream secret detail")
        );
    }
}

#[sqlx::test]
async fn without_provider_keys_the_relay_answers_upstream_unavailable(pool: PgPool) {
    let api = Api::without_provider_keys(pool).await;
    let session = api.sign_in("camille@example.fr").await;

    let token = api
        .call(
            Method::POST,
            "/v1/transcription/token",
            Some(&session),
            Some(token_request("dictation")),
        )
        .await;
    let messages = api
        .call(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()))
        .await;

    assert_eq!(token.body["code"], "upstream_unavailable");
    assert_eq!(messages.body["code"], "upstream_unavailable");
    assert!(api.upstream.received().is_empty());
}

#[sqlx::test]
async fn usage_rows_outlive_a_deleted_account(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.call(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()))
        .await;

    api.call(Method::DELETE, "/v1/me", Some(&session), None).await;

    let rows = usage_rows(&pool).await;
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0]["account_id"], Value::Null);
}

#[sqlx::test]
async fn a_token_refused_by_elevenlabs_is_our_problem_not_the_app_s(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.reply_with(
        StatusCode::UNPROCESSABLE_ENTITY,
        json!({ "detail": "invalid duration" }),
    );

    let body = token_request("meeting_mic");
    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), Some(body))
        .await;

    assert_eq!(answer.status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(answer.body["code"], "upstream_unavailable");
}

#[sqlx::test]
async fn an_answer_already_paid_for_is_returned_even_if_its_usage_row_fails(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    sqlx::query("ALTER TABLE usage_events ADD CONSTRAINT refuse_messages CHECK (kind <> 'messages')")
        .execute(&pool)
        .await
        .unwrap();

    let answer = api
        .call(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()))
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(answer.body, messages_answer("claude-haiku-5-5", "Texte mis en forme."));
}

#[sqlx::test]
async fn a_third_text_call_in_flight_is_refused(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.upstream.answer_after(std::time::Duration::from_millis(300));

    let mut calls = tokio::task::JoinSet::new();
    for _ in 0..3 {
        let request = api.request(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()));
        calls.spawn(api.send_owned(request));
    }
    let mut statuses = calls.join_all().await;
    statuses.sort();

    assert_eq!(
        statuses,
        [StatusCode::OK, StatusCode::OK, StatusCode::TOO_MANY_REQUESTS]
    );
    assert_eq!(api.upstream.received().len(), 2);
    let after = api
        .call(Method::POST, "/v1/messages", Some(&session), Some(haiku_body()))
        .await;
    assert_eq!(after.status, StatusCode::OK, "the slots are given back");
}

/// The notes request of a 3-hour meeting as the app builds it: about 30 000 French words in timestamped turns, the
/// instructions and the JSON schema of the notes.
fn three_hour_meeting_body() -> Value {
    const TURN: &str = "Alors je reprends le point sur le budget : on a décidé qu’on présenterait la nouvelle \
        version à l’équipe commerciale après la réunion de mardi, et Élodie s’occupe du compte rendu détaillé.";
    let words_per_turn = TURN.split_whitespace().count();
    let transcript: Vec<String> = (0..30_000 / words_per_turn)
        .map(|turn| {
            let seconds = turn * 3 * 3600 / (30_000 / words_per_turn);
            let (h, m, s) = (seconds / 3600, seconds / 60 % 60, seconds % 60);
            format!("[{h:02}:{m:02}:{s:02}] Intervenant {}: {TURN}", turn % 4 + 1)
        })
        .collect();
    let user = format!(
        "<meeting platform=\"Google Meet\" started_at=\"2026-12-12T09:00:00Z\" language=\"fr\" />\n<transcript>\n{}\n</transcript>",
        transcript.join("\n")
    );
    let schema = json!({"type":"object","additionalProperties":false,"required":["title","summary","decisions","actions"],
        "properties":{"title":{"type":"string"},"summary":{"type":"string"},
        "decisions":{"type":"array","items":{"type":"string"}},
        "actions":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["text","owner","due"],
        "properties":{"text":{"type":"string"},"owner":{"type":"string"},"due":{"type":"string"}}}}}});
    json!({
        "model": "claude-opus-5-5",
        "max_tokens": 16_000,
        "system": "You write the notes of a meeting from its transcript. ".repeat(25),
        "messages": [{ "role": "user", "content": user }],
        "output_config": { "effort": "medium", "format": { "type": "json_schema", "schema": schema } }
    })
}

#[sqlx::test]
async fn the_notes_of_a_three_hour_meeting_fit_in_the_body_limit(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    let body = three_hour_meeting_body();
    let size = body.to_string().len();
    assert!(
        (150_000..512 * 1024).contains(&size),
        "a 3-hour body weighs {size} bytes"
    );

    let answer = api.call(Method::POST, "/v1/messages", Some(&session), Some(body)).await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(api.upstream.received().len(), 1);
}

#[sqlx::test]
async fn a_body_over_512_kb_is_refused_before_the_provider(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut body = haiku_body();
    body["messages"][0]["content"] = json!("a".repeat(600 * 1024));

    let answer = api.call(Method::POST, "/v1/messages", Some(&session), Some(body)).await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST, "{}", answer.body);
    assert_eq!(answer.body["code"], "invalid_request");
    assert!(api.upstream.received().is_empty());
}
