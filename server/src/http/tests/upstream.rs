//! A local stand-in for ElevenLabs and Anthropic: records every request and answers like them.

use std::sync::{Arc, Mutex};

use axum::Router;
use axum::body::Bytes;
use axum::extract::State;
use axum::http::{HeaderMap, StatusCode, Uri};
use axum::response::IntoResponse;
use serde_json::{Value, json};

pub const ELEVENLABS_KEY: &str = "test-elevenlabs-key";
pub const ANTHROPIC_KEY: &str = "test-anthropic-key";
pub const MINTED_TOKEN: &str = "sutkn_fake_single_use";

#[derive(Debug, Clone)]
pub struct Received {
    pub path_and_query: String,
    pub headers: HeaderMap,
    pub body: Value,
}

#[derive(Clone, Default)]
struct Shared {
    received: Arc<Mutex<Vec<Received>>>,
    /// When set, every path answers this instead of the provider's usual answer.
    forced_reply: Arc<Mutex<Option<(StatusCode, Value)>>>,
    /// How long every answer waits, to hold calls in flight.
    delay: Arc<Mutex<std::time::Duration>>,
}

pub struct FakeUpstream {
    base_url: String,
    shared: Shared,
}

impl FakeUpstream {
    pub async fn start() -> Self {
        let shared = Shared::default();
        let app = Router::new().fallback(answer).with_state(shared.clone());
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let base_url = format!("http://{}", listener.local_addr().unwrap());
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        Self { base_url, shared }
    }

    pub fn base_url(&self) -> String {
        self.base_url.clone()
    }

    pub fn reply_with(&self, status: StatusCode, body: Value) {
        *self.shared.forced_reply.lock().unwrap() = Some((status, body));
    }

    pub fn answer_after(&self, delay: std::time::Duration) {
        *self.shared.delay.lock().unwrap() = delay;
    }

    pub fn received(&self) -> Vec<Received> {
        self.shared.received.lock().unwrap().clone()
    }
}

/// A Messages API answer: the model that answered, its tokens, and a text.
pub fn messages_answer(model: &str, text: &str) -> Value {
    json!({
        "id": "msg_fake",
        "type": "message",
        "role": "assistant",
        "model": model,
        "content": [{ "type": "text", "text": text }],
        "stop_reason": "end_turn",
        "usage": { "input_tokens": 120, "output_tokens": 34 }
    })
}

async fn answer(State(shared): State<Shared>, uri: Uri, headers: HeaderMap, body: Bytes) -> impl IntoResponse {
    let path_and_query = uri.path_and_query().map(|p| p.as_str().to_owned()).unwrap_or_default();
    let body = serde_json::from_slice(&body).unwrap_or(Value::Null);
    let request = Received {
        path_and_query: path_and_query.clone(),
        headers,
        body: body.clone(),
    };
    shared.received.lock().unwrap().push(request);
    let delay = *shared.delay.lock().unwrap();
    tokio::time::sleep(delay).await;
    if let Some((status, reply)) = shared.forced_reply.lock().unwrap().clone() {
        return (status, axum::Json(reply));
    }
    if path_and_query.starts_with("/v1/single-use-token/realtime_scribe") {
        return (StatusCode::OK, axum::Json(json!({ "token": MINTED_TOKEN })));
    }
    let model = body["model"].as_str().unwrap_or("claude-haiku-5-5");
    (
        StatusCode::OK,
        axum::Json(messages_answer(model, "Texte mis en forme.")),
    )
}
