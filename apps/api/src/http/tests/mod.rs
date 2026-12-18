//! The API end to end through the router: a mailer that keeps what it would send, and a fake provider that
//! records what the relay sends it.

mod abuse;
mod acknowledgement;
mod activation;
mod admin;
mod auth;
mod back_office;
mod billing;
mod billing_trouble;
mod budget;
mod deletion;
mod feedback;
mod free_part;
mod income;
mod invitations;
mod leaving_site;
mod leaving_stripe;
mod logs;
mod messages;
mod people;
mod performance;
mod progress;
mod proxy;
mod quota;
mod refunds;
mod renewal;
mod reply;
mod server_timing;
mod source;
mod staying;
mod stopping;
mod stream;
mod stripe;
mod transcription;
mod upstream;
mod windows;
mod withdrawal;
mod withdrawal_alone;
mod wrong_dictation;

use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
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

use super::client_ip::ProxySecret;
use super::version::AppVersion;
use super::{Services, router};
use crate::admin::AdminState;
use crate::admin::access::Admins;
use crate::alert::Alerts;
use crate::auth::AuthState;
use crate::auth::limits::{SignInCaps, SignInLimits};
use crate::auth::trial_history::HistoryKey;
use crate::billing::signature::WebhookSecret;
use crate::billing::stripe::{SecretKey, Stripe};
use crate::billing::{BillingState, PAGES_PER_HOUR};
use crate::email::{Email, MailError, Mailer};
use crate::feedback::FeedbackState;
use crate::progress::ProgressState;
use crate::rate_limit::RateLimiter;
use crate::relay::RelayState;
use crate::relay::anthropic::{Anthropic, Patience};
use crate::relay::caller::CALLS_PER_MINUTE;
use crate::relay::elevenlabs::ElevenLabs;
use crate::usage::access::{self, Allowances};
use crate::usage::quota::Limits;
use crate::windows::WindowsState;
use stripe::FakeStripe;
use upstream::FakeUpstream;

const VERSION: &str = "0.2.0";
/// The admin of the tests, written with another case than the address that signs in.
const ADMINS: &str = "Mathis@Example.FR, ";
const ADMIN_URL: &str = "https://admin.test";
/// Where the Windows form sends the visitor back.
const SITE_URL: &str = "https://site.test";

#[derive(Default)]
struct RecordingMailer {
    sent: Mutex<Vec<Email>>,
    down: AtomicBool,
    /// Sent while down.
    refused: AtomicUsize,
    /// The e-mails of that subject wait until they are let go.
    held: Mutex<Option<&'static str>>,
    let_go: tokio::sync::Notify,
    /// E-mails waiting while held.
    waiting: AtomicUsize,
    /// The e-mails of that subject are refused, the others leave.
    refused_subject: Mutex<Option<&'static str>>,
}

impl RecordingMailer {
    fn hold(&self, subject: &'static str) {
        *self.held.lock().unwrap() = Some(subject);
    }

    fn let_go(&self) {
        *self.held.lock().unwrap() = None;
        self.let_go.notify_waiters();
    }

    fn is_held(&self, email: &Email) -> bool {
        *self.held.lock().unwrap() == Some(email.subject.as_str())
    }

    fn refuses(&self, subject: Option<&'static str>) {
        *self.refused_subject.lock().unwrap() = subject;
    }
}

#[async_trait]
impl Mailer for RecordingMailer {
    async fn send(&self, email: &Email) -> Result<(), MailError> {
        loop {
            let let_go = self.let_go.notified();
            if !self.is_held(email) {
                break;
            }
            self.waiting.fetch_add(1, Ordering::SeqCst);
            let_go.await;
            self.waiting.fetch_sub(1, Ordering::SeqCst);
        }
        let is_refused = *self.refused_subject.lock().unwrap() == Some(email.subject.as_str());
        if self.down.load(Ordering::Relaxed) || is_refused {
            self.refused.fetch_add(1, Ordering::Relaxed);
            return Err(MailError::Unreachable);
        }
        self.sent.lock().unwrap().push(email.clone());
        Ok(())
    }
}

/// What the app sends for one socket: it chooses the id, to report a token whose answer never arrived.
fn token_request(purpose: &str) -> Value {
    json!({ "purpose": purpose, "token_id": uuid::Uuid::new_v4() })
}

/// What a test may change; the rest is as in production, without the configured amounts.
struct Setup {
    caps: SignInCaps,
    /// Whether the server has its provider keys.
    provider_keys: bool,
    stripe_key: bool,
    admins: &'static str,
    admin_url: Option<&'static str>,
    reply_to: Option<&'static str>,
    allowances: Allowances,
    patience: Patience,
    /// The secret of the proxy in front; none, as in a local run.
    proxy_secret: Option<&'static str>,
}

impl Default for Setup {
    fn default() -> Self {
        Self {
            caps: test_caps(),
            provider_keys: true,
            stripe_key: true,
            admins: ADMINS,
            admin_url: Some(ADMIN_URL),
            reply_to: None,
            allowances: test_allowances(),
            patience: Patience::default(),
            proxy_secret: None,
        }
    }
}

struct Api {
    router: Router,
    mailer: Arc<RecordingMailer>,
    upstream: FakeUpstream,
    stripe: FakeStripe,
    /// What the nightly reading uses.
    billing: BillingState,
    /// What the nightly work on invitations uses.
    auth: AuthState,
}

struct Answer {
    status: StatusCode,
    body: Value,
    raw: Vec<u8>,
    location: Option<String>,
}

impl Api {
    async fn new(pool: PgPool) -> Self {
        Self::with(pool, Setup::default()).await
    }

    async fn with(pool: PgPool, setup: Setup) -> Self {
        let upstream = FakeUpstream::start().await;
        let key = |key: &str| setup.provider_keys.then(|| key.to_owned());
        let mailer = Arc::new(RecordingMailer::default());
        let admins = Admins::parse(setup.admins).unwrap();
        let alerts = Alerts::new(pool.clone(), mailer.clone(), admins.emails());
        let allowances = Arc::new(setup.allowances);
        let elevenlabs = ElevenLabs::new(upstream.base_url(), key(upstream::ELEVENLABS_KEY)).unwrap();
        let anthropic = Anthropic::new(upstream.base_url(), key(upstream::ANTHROPIC_KEY), setup.patience).unwrap();
        let relay = RelayState {
            pool: pool.clone(),
            allowances: allowances.clone(),
            alerts: alerts.clone(),
            calls: Arc::new(RateLimiter::per_minute(CALLS_PER_MINUTE)),
            text_calls: Default::default(),
            elevenlabs: Arc::new(elevenlabs),
            anthropic: Arc::new(anthropic),
        };
        let limits = Arc::new(SignInLimits::new(&setup.caps));
        let admin = AdminState {
            pool: pool.clone(),
            admins: Arc::new(admins),
            url: setup.admin_url.map(Into::into),
            mailer: mailer.clone(),
            reply_to: setup.reply_to.map(Into::into),
            limits: limits.clone(),
            allowances: allowances.clone(),
            eur_per_usd: 0.5,
            site_url: SITE_URL.into(),
        };
        let feedback = FeedbackState {
            pool: pool.clone(),
            alerts: alerts.clone(),
            anonymous: Arc::new(RateLimiter::per_hour(crate::feedback::record::ANONYMOUS_PER_HOUR)),
        };
        let progress = ProgressState {
            pool: pool.clone(),
            history_key: HistoryKey::new("a-key-for-the-tests-of-32-characters").unwrap(),
        };
        let stripe = FakeStripe::start().await;
        let key = SecretKey::for_tests(stripe::KEY.to_owned()).filter(|_| setup.stripe_key);
        let billing = BillingState {
            pool: pool.clone(),
            stripe: Arc::new(Stripe::new(stripe.base_url(), key).unwrap()),
            webhook_secret: Some(WebhookSecret::new(stripe::WEBHOOK_SECRET)),
            history_key: HistoryKey::new("a-key-for-the-tests-of-32-characters").unwrap(),
            alerts: alerts.clone(),
            public_url: "https://api.test".into(),
            site_url: SITE_URL.into(),
            mailer: mailer.clone(),
            limits: limits.clone(),
            pages: Arc::new(RateLimiter::per_hour(PAGES_PER_HOUR)),
            leaving_form: Default::default(),
            turns: Default::default(),
        };
        let windows = WindowsState::new(
            pool.clone(),
            mailer.clone(),
            alerts.clone(),
            limits.clone(),
            "https://api.test".into(),
            SITE_URL.into(),
        );
        let auth = AuthState {
            pool,
            mailer: mailer.clone(),
            alerts,
            public_url: "https://api.test".into(),
            limits,
            history_key: HistoryKey::new("a-key-for-the-tests-of-32-characters").unwrap(),
            allowances,
            site_url: SITE_URL.into(),
            invitation_form: Default::default(),
        };
        let peer: SocketAddr = "192.0.2.10:50000".parse().unwrap();
        let services = Services {
            auth: auth.clone(),
            relay,
            billing: billing.clone(),
            feedback,
            progress,
            admin,
            windows,
        };
        let proxy = setup.proxy_secret.map(|secret| ProxySecret::new(secret).unwrap());
        let router = router(services, AppVersion::parse(VERSION).unwrap(), proxy).layer(MockConnectInfo(peer));
        Self {
            router,
            mailer,
            upstream,
            stripe,
            billing,
            auth,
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
        let location = response
            .headers()
            .get("location")
            .map(|value| value.to_str().unwrap().to_owned());
        let raw = response.into_body().collect().await.unwrap().to_bytes().to_vec();
        let body = serde_json::from_slice(&raw).unwrap_or(Value::Null);
        Answer {
            status,
            body,
            raw,
            location,
        }
    }

    /// For an answer that breaks on the way.
    async fn call_ignoring_the_body(&self, method: Method, path: &str, session: &str, body: Value) {
        let request = self.request(method, path, Some(session), Some(body));
        let response = self.router.clone().oneshot(request).await.unwrap();
        let _ = response.into_body().collect().await;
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

async fn sql(pool: &PgPool, statement: &'static str) {
    sqlx::query(statement).execute(pool).await.unwrap();
}

/// For what the server does after it answered.
async fn until(what: &str, mut is_done: impl AsyncFnMut() -> bool) {
    for _ in 0..500 {
        if is_done().await {
            return;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    panic!("not in five seconds: {what}");
}

async fn usage_rows(pool: &PgPool) -> Vec<Value> {
    sqlx::query_scalar("SELECT to_jsonb(u) FROM usage_events u ORDER BY at")
        .fetch_all(pool)
        .await
        .unwrap()
}

async fn count(pool: &PgPool, query: &'static str) -> i64 {
    sqlx::query_scalar(query).fetch_one(pool).await.unwrap()
}

/// The production defaults: 60 min of dictation, 3 h per meeting stream, 0.50 $ of text a day; 10 $ a day for all
/// the trials, as much for the testers and for the free part.
fn test_allowances() -> Allowances {
    Allowances {
        trial: Limits {
            dictation_seconds: 3600,
            meeting_seconds: 3 * 3600,
            text_microdollars: 500_000,
            transcription_tokens: 300,
            meeting_tokens: 30,
            active_meeting_tokens: 3,
        },
        friend: access::FRIEND,
        subscriber: access::SUBSCRIBER,
        free: access::FREE,
        trials_daily_microdollars: 10_000_000,
        testers_daily_microdollars: 10_000_000,
        free_daily_microdollars: 10_000_000,
    }
}

/// The production defaults.
fn test_caps() -> SignInCaps {
    SignInCaps {
        links_per_email_per_hour: 5,
        links_per_ip_per_hour: 20,
        links_per_ip_per_day: 40,
        mails_per_day: 280,
        sign_ins_per_ip_per_hour: 60,
        new_accounts_per_ip_per_day: 10,
    }
}

fn session_body(proof: Value) -> Value {
    let mut body = json!({ "device_name": "Mac de test", "app_version": VERSION });
    body.as_object_mut().unwrap().extend(proof.as_object().unwrap().clone());
    body
}
