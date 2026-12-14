//! The API end to end through the router: a mailer that keeps what it would send, and a fake provider that
//! records what the relay sends it.

mod admin;
mod auth;
mod logs;
mod quota;
mod relay;
mod stream;
mod upstream;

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
use crate::admin::AdminState;
use crate::admin::access::Admins;
use crate::auth::AuthState;
use crate::auth::rate_limit::SignInLimits;
use crate::email::{Email, MailError, Mailer};
use crate::relay::RelayState;
use crate::relay::anthropic::Anthropic;
use crate::relay::elevenlabs::ElevenLabs;
use crate::usage::quota::Limits;
use upstream::FakeUpstream;

const VERSION: &str = "0.2.0";
/// The admin of the tests, written with another case than the address that signs in.
const ADMINS: &str = "Mathis@Example.FR, ";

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

/// What the app sends for one socket: it chooses the id, to report a token whose answer never arrived.
fn token_request(purpose: &str) -> Value {
    json!({ "purpose": purpose, "token_id": uuid::Uuid::new_v4() })
}

/// Whether the server has its provider keys.
enum ProviderKeys {
    Present,
    Missing,
}

struct Api {
    router: Router,
    mailer: Arc<RecordingMailer>,
    upstream: FakeUpstream,
}

struct Answer {
    status: StatusCode,
    body: Value,
    raw: Vec<u8>,
}

impl Api {
    async fn new(pool: PgPool) -> Self {
        Self::build(pool, SignInLimits::new(5, 20), ProviderKeys::Present, ADMINS).await
    }

    async fn with_admins(pool: PgPool, admins: &str) -> Self {
        Self::build(pool, SignInLimits::new(5, 20), ProviderKeys::Present, admins).await
    }

    async fn with_limits(pool: PgPool, limits: SignInLimits) -> Self {
        Self::build(pool, limits, ProviderKeys::Present, ADMINS).await
    }

    async fn without_provider_keys(pool: PgPool) -> Self {
        Self::build(pool, SignInLimits::new(5, 20), ProviderKeys::Missing, ADMINS).await
    }

    async fn build(pool: PgPool, limits: SignInLimits, keys: ProviderKeys, admins: &str) -> Self {
        let upstream = FakeUpstream::start().await;
        let (elevenlabs_key, anthropic_key) = match keys {
            ProviderKeys::Present => (
                Some(upstream::ELEVENLABS_KEY.to_owned()),
                Some(upstream::ANTHROPIC_KEY.to_owned()),
            ),
            ProviderKeys::Missing => (None, None),
        };
        let quotas = Arc::new(test_quotas());
        let relay = RelayState {
            pool: pool.clone(),
            quotas: quotas.clone(),
            text_calls: Default::default(),
            elevenlabs: Arc::new(ElevenLabs::new(upstream.base_url(), elevenlabs_key).unwrap()),
            anthropic: Arc::new(Anthropic::new(upstream.base_url(), anthropic_key).unwrap()),
        };
        let admin = AdminState {
            pool: pool.clone(),
            admins: Arc::new(Admins::parse(admins).unwrap()),
            eur_per_usd: 0.5,
        };
        let mailer = Arc::new(RecordingMailer::default());
        let auth = AuthState {
            pool,
            mailer: mailer.clone(),
            public_url: "https://api.test".into(),
            limits: Arc::new(limits),
            quotas,
        };
        let peer: SocketAddr = "192.0.2.10:50000".parse().unwrap();
        let router =
            router(auth, relay, admin, AppVersion::parse(VERSION).unwrap(), false).layer(MockConnectInfo(peer));
        Self {
            router,
            mailer,
            upstream,
        }
    }

    async fn call(&self, method: Method, path: &str, session: Option<&str>, body: Option<Value>) -> Answer {
        self.call_with_headers(method, path, session, &[], body).await
    }

    async fn call_with_headers(
        &self,
        method: Method,
        path: &str,
        session: Option<&str>,
        headers: &[(&str, &str)],
        body: Option<Value>,
    ) -> Answer {
        let mut request = self.request(method, path, session, body);
        for (name, value) in headers {
            let name = axum::http::HeaderName::try_from(*name).unwrap();
            request.headers_mut().insert(name, value.parse().unwrap());
        }
        self.send(request).await
    }

    fn request(&self, method: Method, path: &str, session: Option<&str>, body: Option<Value>) -> Request<Body> {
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
        request.unwrap()
    }

    /// For requests sent at once from several tasks.
    fn send_owned(&self, request: Request<Body>) -> impl Future<Output = StatusCode> + Send + 'static {
        let router = self.router.clone();
        async move { router.oneshot(request).await.unwrap().status() }
    }

    async fn send(&self, request: Request<Body>) -> Answer {
        let response = self.router.clone().oneshot(request).await.unwrap();
        let status = response.status();
        let raw = response.into_body().collect().await.unwrap().to_bytes().to_vec();
        let body = serde_json::from_slice(&raw).unwrap_or(Value::Null);
        Answer { status, body, raw }
    }

    async fn request_link(&self, email: &str) -> Answer {
        let body = json!({ "email": email, "device_name": "Mac de test" });
        self.call(Method::POST, "/v1/auth/link", None, Some(body)).await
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
        let body = session_body(json!({ "token": token }));
        let answer = self.call(Method::POST, "/v1/auth/session", None, Some(body)).await;
        assert_eq!(answer.status, StatusCode::OK, "{}", answer.body);
        answer.body["session"].as_str().unwrap().to_owned()
    }
}

/// The production defaults: 60 min of dictation, 3 h per meeting stream, 0.50 $ of text a day.
fn test_quotas() -> Limits {
    Limits {
        dictation_seconds: 3600,
        meeting_seconds: 3 * 3600,
        text_microdollars: 500_000,
        transcription_tokens: 300,
        active_meeting_tokens: 3,
    }
}

fn session_body(proof: Value) -> Value {
    let mut body = json!({ "device_name": "Mac de test", "app_version": VERSION });
    body.as_object_mut().unwrap().extend(proof.as_object().unwrap().clone());
    body
}
