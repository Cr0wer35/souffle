//! The API end to end through the router, with a mailer that keeps what it would send.

use std::net::SocketAddr;
use std::sync::{Arc, Mutex};

use async_trait::async_trait;
use axum::Router;
use axum::body::Body;
use axum::extract::connect_info::MockConnectInfo;
use axum::http::{Method, Request, StatusCode};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sqlx::PgPool;
use tower::ServiceExt;

use super::router;
use super::version::AppVersion;
use crate::auth::AuthState;
use crate::auth::rate_limit::SignInLimits;
use crate::email::{Email, MailError, Mailer};

const VERSION: &str = "0.2.0";

#[derive(Default)]
struct RecordingMailer {
    sent: Mutex<Vec<Email>>,
}

#[async_trait]
impl Mailer for RecordingMailer {
    async fn send(&self, email: &Email) -> Result<(), MailError> {
        self.sent.lock().unwrap().push(email.clone());
        Ok(())
    }
}

struct Api {
    router: Router,
    mailer: Arc<RecordingMailer>,
}

struct Answer {
    status: StatusCode,
    body: Value,
    raw: Vec<u8>,
}

impl Api {
    fn new(pool: PgPool) -> Self {
        Self::with_limits(pool, SignInLimits::new(5, 20))
    }

    fn with_limits(pool: PgPool, limits: SignInLimits) -> Self {
        let mailer = Arc::new(RecordingMailer::default());
        let auth = AuthState {
            pool,
            mailer: mailer.clone(),
            public_url: "https://api.test".into(),
            limits: Arc::new(limits),
        };
        let peer: SocketAddr = "192.0.2.10:50000".parse().unwrap();
        let router = router(auth, AppVersion::parse(VERSION).unwrap(), false).layer(MockConnectInfo(peer));
        Self { router, mailer }
    }

    async fn call(&self, method: Method, path: &str, session: Option<&str>, body: Option<Value>) -> Answer {
        let mut request = Request::builder()
            .method(method)
            .uri(path)
            .header("x-souffle-version", VERSION);
        if let Some(session) = session {
            request = request.header("authorization", format!("Bearer {session}"));
        }
        let request = match body {
            Some(body) => request
                .header("content-type", "application/json")
                .body(Body::from(body.to_string())),
            None => request.body(Body::empty()),
        };
        self.send(request.unwrap()).await
    }

    async fn send(&self, request: Request<Body>) -> Answer {
        let response = self.router.clone().oneshot(request).await.unwrap();
        let status = response.status();
        let raw = response.into_body().collect().await.unwrap().to_bytes().to_vec();
        let body = serde_json::from_slice(&raw).unwrap_or(Value::Null);
        Answer { status, body, raw }
    }

    async fn request_link(&self, email: &str) -> Answer {
        self.call(
            Method::POST,
            "/v1/auth/link",
            None,
            Some(json!({ "email": email, "device_name": "Mac de test" })),
        )
        .await
    }

    /// The token and the code from the last e-mail sent.
    fn last_secrets(&self) -> (String, String) {
        let sent = self.mailer.sent.lock().unwrap();
        let text = &sent.last().expect("an e-mail was sent").text;
        let token = text.split("token=").nth(1).unwrap()[..64].to_owned();
        let code = text
            .lines()
            .find(|line| line.len() == 6 && line.bytes().all(|b| b.is_ascii_digit()))
            .unwrap();
        (token, code.to_owned())
    }

    async fn sign_in(&self, email: &str) -> String {
        assert_eq!(self.request_link(email).await.status, StatusCode::ACCEPTED);
        let (token, _) = self.last_secrets();
        let answer = self
            .call(
                Method::POST,
                "/v1/auth/session",
                None,
                Some(session_body(json!({ "token": token }))),
            )
            .await;
        assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
        answer.body["session"].as_str().unwrap().to_owned()
    }
}

fn session_body(proof: Value) -> Value {
    let mut body = json!({ "device_name": "Mac de test", "app_version": VERSION });
    body.as_object_mut().unwrap().extend(proof.as_object().unwrap().clone());
    body
}

#[sqlx::test]
async fn the_link_answer_is_the_same_for_a_known_and_an_unknown_address(pool: PgPool) {
    let api = Api::new(pool);
    api.sign_in("connu@example.fr").await;

    let known = api.request_link("connu@example.fr").await;
    let unknown = api.request_link("inconnu@example.fr").await;

    assert_eq!(known.status, StatusCode::ACCEPTED);
    assert_eq!(unknown.status, StatusCode::ACCEPTED);
    assert_eq!(known.raw, unknown.raw);
    assert_eq!(api.mailer.sent.lock().unwrap().len(), 3, "both addresses get an e-mail");
}

#[sqlx::test]
async fn the_sixth_link_in_an_hour_for_one_address_is_rate_limited(pool: PgPool) {
    let api = Api::new(pool);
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
    let api = Api::with_limits(pool, SignInLimits::new(5, 2));
    api.request_link("a@example.fr").await;
    api.request_link("b@example.fr").await;

    assert_eq!(api.request_link("c@example.fr").await.body["code"], "rate_limited");
}

#[sqlx::test]
async fn a_link_opens_a_session_that_signing_out_ends(pool: PgPool) {
    let api = Api::new(pool);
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
    let api = Api::new(pool);
    api.request_link("camille@example.fr").await;
    let (_, code) = api.last_secrets();

    let proof = json!({ "email": "camille@example.fr", "code": code });
    let answer = api
        .call(Method::POST, "/v1/auth/session", None, Some(session_body(proof)))
        .await;

    assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
    assert_eq!(answer.body["account"]["email"], "camille@example.fr");
}

#[sqlx::test]
async fn a_reused_link_answers_invalid_link(pool: PgPool) {
    let api = Api::new(pool);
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
    let api = Api::new(pool.clone());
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
    let api = Api::new(pool);

    let answer = api.call(Method::GET, "/v1/me", None, None).await;

    assert_eq!(answer.status, StatusCode::UNAUTHORIZED);
    assert_eq!(answer.body["code"], "signed_out");
}

#[sqlx::test]
async fn an_old_or_missing_version_must_upgrade(pool: PgPool) {
    let api = Api::new(pool);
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
    let api = Api::new(pool);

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
    let api = Api::new(pool);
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
