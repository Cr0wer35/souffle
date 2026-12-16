//! A local stand-in for ElevenLabs and Anthropic: records every request and answers like them.

use std::sync::{Arc, Mutex};

use axum::Router;
use axum::body::{Body, Bytes};
use axum::extract::State;
use axum::http::{HeaderMap, StatusCode, Uri, header};
use axum::response::{IntoResponse, Response};
use serde_json::{Value, json};
use tokio::sync::mpsc;
use tokio_stream::wrappers::ReceiverStream;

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
    /// The connection breaks after this many streamed events.
    stream_cut_after: Arc<Mutex<Option<usize>>>,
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

    pub fn cut_streams_after(&self, events: usize) {
        *self.shared.stream_cut_after.lock().unwrap() = Some(events);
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

/// The same answer as it streams, one server-sent event each; most of the prompt comes from the cache.
pub fn streamed_events(model: &str) -> Vec<String> {
    let usage = json!({
        "input_tokens": 120, "cache_creation_input_tokens": 400, "cache_read_input_tokens": 2000, "output_tokens": 1
    });
    let events = [
        json!({ "type": "message_start", "message": { "id": "msg_fake", "model": model, "usage": usage } }),
        json!({ "type": "content_block_start", "index": 0, "content_block": { "type": "text", "text": "" } }),
        json!({ "type": "content_block_delta", "index": 0, "delta": { "type": "text_delta", "text": "Texte " } }),
        json!({ "type": "content_block_delta", "index": 0, "delta": { "type": "text_delta", "text": "mis en forme." } }),
        json!({ "type": "content_block_stop", "index": 0 }),
        json!({ "type": "message_delta", "delta": { "stop_reason": "end_turn" }, "usage": { "output_tokens": 34 } }),
        json!({ "type": "message_stop" }),
    ];
    let named = |event: &Value| format!("event: {}\ndata: {event}\n\n", event["type"].as_str().unwrap());
    events.iter().map(named).collect()
}

/// Events leave one by one, `delay` apart.
fn stream(model: &str, delay: std::time::Duration, cut_after: Option<usize>) -> Response {
    let events = streamed_events(model);
    let (sender, receiver) = mpsc::channel::<Result<String, std::io::Error>>(1);
    tokio::spawn(async move {
        for (index, event) in events.into_iter().enumerate() {
            if cut_after == Some(index) {
                let _ = sender.send(Err(std::io::Error::other("cut"))).await;
                return;
            }
            if sender.send(Ok(event)).await.is_err() {
                return;
            }
            tokio::time::sleep(delay).await;
        }
    });
    let body = Body::from_stream(ReceiverStream::new(receiver));
    ([(header::CONTENT_TYPE, "text/event-stream; charset=utf-8")], body).into_response()
}

async fn answer(State(shared): State<Shared>, uri: Uri, headers: HeaderMap, body: Bytes) -> Response {
    // As ElevenLabs does (seen on 2026-12-16): a POST that does not say its length is refused, even an empty one.
    if !headers.contains_key(axum::http::header::CONTENT_LENGTH) {
        return StatusCode::LENGTH_REQUIRED.into_response();
    }
    let path_and_query = uri.path_and_query().map(|p| p.as_str().to_owned()).unwrap_or_default();
    let body = serde_json::from_slice(&body).unwrap_or(Value::Null);
    let request = Received {
        path_and_query: path_and_query.clone(),
        headers,
        body: body.clone(),
    };
    shared.received.lock().unwrap().push(request);
    let delay = *shared.delay.lock().unwrap();
    let model = body["model"].as_str().unwrap_or("claude-haiku-5-5");
    let forced_reply = shared.forced_reply.lock().unwrap().clone();
    if forced_reply.is_none() && body["stream"] == true {
        return stream(model, delay, *shared.stream_cut_after.lock().unwrap());
    }
    tokio::time::sleep(delay).await;
    if let Some((status, reply)) = forced_reply {
        return (status, axum::Json(reply)).into_response();
    }
    if path_and_query.starts_with("/v1/single-use-token/realtime_scribe") {
        return axum::Json(json!({ "token": MINTED_TOKEN })).into_response();
    }
    axum::Json(messages_answer(model, "Texte mis en forme.")).into_response()
}
