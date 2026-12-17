//! Transcription tokens through the router, against the fake provider: what is minted, reported and recorded.

use axum::http::{Method, StatusCode};
use serde_json::json;
use sqlx::PgPool;

use super::upstream::{ELEVENLABS_KEY, MINTED_TOKEN};
use super::{Api, token_request, usage_rows};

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
async fn a_meeting_token_lasts_half_an_hour(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let body = token_request("meeting_system");
    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), Some(body))
        .await;

    assert_eq!(answer.body["max_seconds"], 1800);
    assert!(
        api.upstream.received()[0]
            .path_and_query
            .ends_with("max_session_duration_seconds=1800")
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
    let row = &usage_rows(&pool).await[0];
    assert_eq!(row["seconds_reported"], 600);
    assert_eq!(row["cost_microdollars"], 45_000);
}

#[sqlx::test]
async fn a_report_brings_the_cost_down_and_the_shared_budget_only_to_its_floor(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    for purpose in ["dictation", "meeting_mic"] {
        let token = token_request(purpose);
        let report = json!({ "token_id": token["token_id"], "seconds": 0 });
        api.call(Method::POST, "/v1/transcription/token", Some(&session), Some(token))
            .await;
        api.call(Method::POST, "/v1/transcription/usage", Some(&session), Some(report))
            .await;
    }

    let rows = usage_rows(&pool).await;

    assert_eq!(rows[0]["cost_microdollars"], 0);
    assert_eq!(rows[0]["unpaid_microdollars"], 9000, "two minutes of dictation");
    assert_eq!(rows[1]["cost_microdollars"], 0);
    assert_eq!(rows[1]["unpaid_microdollars"], 135_000, "all of a meeting token");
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
async fn a_token_refused_by_elevenlabs_is_our_problem_not_the_app_s(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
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
    let row = &usage_rows(&pool).await[0];
    assert_eq!(row["cost_microdollars"], 0, "no token, no cost");
    assert_eq!(row["unpaid_microdollars"], 0);
}

#[sqlx::test]
async fn meeting_tokens_asked_at_once_stay_under_their_cap(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;

    let mut calls = tokio::task::JoinSet::new();
    for _ in 0..8 {
        let body = Some(token_request("meeting_mic"));
        calls.spawn(api.send_owned(api.request(Method::POST, "/v1/transcription/token", Some(&session), body)));
    }
    let statuses = calls.join_all().await;

    let passed = statuses.iter().filter(|status| **status == StatusCode::OK).count();
    assert_eq!(passed, 3, "{statuses:?}");
}

#[sqlx::test]
async fn a_token_comes_with_the_settings_of_its_socket(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut body = token_request("meeting_mic");
    body["language"] = json!("fr");
    body["removes_fillers"] = json!(true);

    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), Some(body))
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    let expected = json!([
        ["model_id", "scribe_v3_live"],
        ["audio_format", "pcm_16000"],
        ["language_code", "fr"],
        ["no_verbatim", "true"],
        ["commit_strategy", "vad"],
        ["include_timestamps", "true"]
    ]);
    assert_eq!(answer.body["settings"], expected);
}

#[sqlx::test]
async fn an_app_that_sends_only_a_purpose_is_answered_as_before(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;
    let request = token_request("dictation");

    let mut answer = api
        .call(
            Method::POST,
            "/v1/transcription/token",
            Some(&session),
            Some(request.clone()),
        )
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    let fields = answer.body.as_object_mut().unwrap();
    let added = fields.remove("settings");
    assert_eq!(
        added,
        Some(json!([["model_id", "scribe_v3_live"], ["audio_format", "pcm_16000"]]))
    );
    assert!(fields.remove("expires_at").unwrap().is_string());
    let before = json!({ "token_id": request["token_id"], "token": MINTED_TOKEN, "max_seconds": 600 });
    assert_eq!(answer.body, before);
}

#[sqlx::test]
async fn a_language_that_is_not_one_takes_no_token(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let mut body = token_request("dictation");
    body["language"] = json!("fr&model_id=other");

    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(&session), Some(body))
        .await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    assert_eq!(answer.body["code"], "invalid_request");
    assert!(usage_rows(&pool).await.is_empty());
    assert!(api.upstream.received().is_empty());
}
