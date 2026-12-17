//! Sign-in, sessions, account deletion, the version gate and the pages outside `/v1`.

use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use serde_json::json;
use sqlx::PgPool;

use super::{Api, Setup, session_body, test_caps};
use crate::auth::limits::SignInCaps;

#[sqlx::test]
async fn the_link_answer_is_the_same_for_a_known_and_an_unknown_address(pool: PgPool) {
    let api = Api::new(pool).await;
    api.sign_in("connu@example.fr").await;

    let known = api.request_link("connu@example.fr").await;
    let unknown = api.request_link("inconnu@example.fr").await;

    assert_eq!(known.status, StatusCode::ACCEPTED);
    assert_eq!(unknown.status, StatusCode::ACCEPTED);
    for answer in [&known, &unknown] {
        let fields: Vec<_> = answer.body.as_object().unwrap().keys().collect();
        assert_eq!(fields, ["request_id"]);
    }
    assert_eq!(api.mailer.sent.lock().unwrap().len(), 3, "both addresses get an e-mail");
}

#[sqlx::test]
async fn the_sixth_link_in_an_hour_for_one_address_is_rate_limited(pool: PgPool) {
    let api = Api::new(pool).await;
    for _ in 0..5 {
        assert_eq!(
            api.request_link("camille@example.fr").await.status,
            StatusCode::ACCEPTED
        );
    }

    let refused = api.request_link("Camille@Example.fr ").await;

    assert_eq!(refused.status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(refused.body["code"], "rate_limited");
    assert_eq!(api.mailer.sent.lock().unwrap().len(), 5);
}

#[sqlx::test]
async fn links_from_one_ip_are_rate_limited(pool: PgPool) {
    let caps = SignInCaps {
        links_per_ip_per_hour: 2,
        ..test_caps()
    };
    let api = Api::with(
        pool,
        Setup {
            caps,
            ..Setup::default()
        },
    )
    .await;
    api.request_link("a@example.fr").await;
    api.request_link("b@example.fr").await;

    assert_eq!(api.request_link("c@example.fr").await.body["code"], "rate_limited");
}

#[sqlx::test]
async fn a_link_opens_a_session_that_signing_out_ends(pool: PgPool) {
    let api = Api::new(pool).await;
    let session = api.sign_in("camille@example.fr").await;

    let me = api.call(Method::GET, "/v1/me", Some(&session), None).await;
    assert_eq!(me.status, StatusCode::OK);
    assert_eq!(me.body["email"], "camille@example.fr");
    assert_eq!(me.body["plan"], "trial");
    assert!(me.body["trial_ends_at"].is_string());

    assert_eq!(
        api.call(Method::DELETE, "/v1/session", Some(&session), None)
            .await
            .status,
        StatusCode::NO_CONTENT
    );
    let after = api.call(Method::GET, "/v1/me", Some(&session), None).await;
    assert_eq!(after.status, StatusCode::UNAUTHORIZED);
    assert_eq!(after.body["code"], "signed_out");
}

#[sqlx::test]
async fn the_code_opens_a_session(pool: PgPool) {
    let api = Api::new(pool).await;
    let request = api.request_link("camille@example.fr").await;
    let (_, code) = api.last_secrets();

    let proof = json!({ "request_id": request.body["request_id"], "code": code });
    let answer = api
        .call(Method::POST, "/v1/auth/session", None, Some(session_body(proof)))
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(answer.body["account"]["email"], "camille@example.fr");
}

#[sqlx::test]
async fn a_reused_link_answers_invalid_link(pool: PgPool) {
    let api = Api::new(pool).await;
    api.sign_in("camille@example.fr").await;
    let (token, _) = api.last_secrets();

    let again = api
        .call(
            Method::POST,
            "/v1/auth/session",
            None,
            Some(session_body(json!({ "token": token }))),
        )
        .await;

    assert_eq!(again.status, StatusCode::BAD_REQUEST);
    assert_eq!(again.body["code"], "invalid_link");
}

#[sqlx::test]
async fn deleting_the_account_ends_its_sessions(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    assert_eq!(
        api.call(Method::DELETE, "/v1/me", Some(&session), None).await.status,
        StatusCode::NO_CONTENT
    );

    assert_eq!(
        api.call(Method::GET, "/v1/me", Some(&session), None).await.body["code"],
        "signed_out"
    );
    let rows: i64 = sqlx::query_scalar("SELECT (SELECT count(*) FROM accounts) + (SELECT count(*) FROM sessions) + (SELECT count(*) FROM login_tokens)")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(rows, 0);
}

#[sqlx::test]
async fn a_request_without_a_session_is_signed_out(pool: PgPool) {
    let api = Api::new(pool).await;

    let answer = api.call(Method::GET, "/v1/me", None, None).await;

    assert_eq!(answer.status, StatusCode::UNAUTHORIZED);
    assert_eq!(answer.body["code"], "signed_out");
}

#[sqlx::test]
async fn an_old_or_missing_version_must_upgrade(pool: PgPool) {
    let api = Api::new(pool).await;
    let request = |version: Option<&str>| {
        let builder = Request::builder().method(Method::GET).uri("/v1/me");
        let builder = match version {
            Some(version) => builder.header("x-souffle-version", version),
            None => builder,
        };
        builder.body(Body::empty()).unwrap()
    };

    for version in [None, Some("0.1.9"), Some("n'importe quoi")] {
        let answer = api.send(request(version)).await;
        assert_eq!(answer.status, StatusCode::UPGRADE_REQUIRED, "{version:?}");
        assert_eq!(answer.body["code"], "upgrade_required");
    }
    // 0.10.0 est plus récent que 0.2.0 : on compare des nombres, pas du texte.
    assert_eq!(api.send(request(Some("0.10.0"))).await.body["code"], "signed_out");
}

#[sqlx::test]
async fn a_malformed_request_answers_invalid_request(pool: PgPool) {
    let api = Api::new(pool).await;

    let answer = api
        .call(
            Method::POST,
            "/v1/auth/link",
            None,
            Some(json!({ "email": "pas une adresse" })),
        )
        .await;

    assert_eq!(answer.status, StatusCode::BAD_REQUEST);
    assert_eq!(answer.body["code"], "invalid_request");
}

#[sqlx::test]
async fn the_open_page_hands_the_token_to_the_app(pool: PgPool) {
    let api = Api::new(pool).await;
    let token = "ab".repeat(32);
    let request = |uri: String| Request::builder().uri(uri).body(Body::empty()).unwrap();

    let page = api.send(request(format!("/auth/open?token={token}"))).await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(
        String::from_utf8(page.raw)
            .unwrap()
            .contains(&format!("souffle://signin?token={token}"))
    );

    let broken = api
        .send(request("/auth/open?token=%22%3E%3Cscript%3E".to_owned()))
        .await;
    assert_eq!(broken.status, StatusCode::BAD_REQUEST);
    assert!(!String::from_utf8(broken.raw).unwrap().contains("<script>"));
}

#[sqlx::test]
async fn health_answers_without_version_or_session_and_tells_when_the_database_is_gone(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let get = |path: &str| Request::builder().uri(path).body(Body::empty()).unwrap();

    assert_eq!(api.send(get("/health")).await.status, StatusCode::OK);
    pool.close().await;
    assert_eq!(api.send(get("/health")).await.status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(
        api.send(get("/live")).await.status,
        StatusCode::OK,
        "the proxy keeps sending requests here: our 503, not its 404"
    );
}
