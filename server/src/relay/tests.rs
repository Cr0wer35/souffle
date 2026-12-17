//! The allowlist: what may leave for Anthropic with Souffle's key.

use serde_json::{Value, json};

use super::allowlist::{self, AllowedRequest, FALLBACK_BETA};
use super::answer_usage::{AnswerUsage, StreamMeter};
use super::in_flight::InFlight;
use crate::usage::record::TextUsage;

const USER: &str = "6f1c2a8e-0000-4000-8000-000000000001";

fn app_body() -> Value {
    json!({
        "model": "claude-haiku-5-5",
        "max_tokens": 1024,
        "output_config": { "effort": "low" },
        "system": "Mets en forme.",
        "messages": [{ "role": "user", "content": "bonjour" }],
        "thinking": { "type": "disabled" }
    })
}

fn with(field: &str, value: Value) -> Value {
    let mut body = app_body();
    body[field] = value;
    body
}

fn refused(body: Value) -> bool {
    allowlist::check(body, None, USER).is_err()
}

#[test]
fn the_app_s_formatting_body_passes_with_metadata_rewritten() {
    let allowed = allowlist::check(with("metadata", json!({ "user_id": "camille@example.fr" })), None, USER).unwrap();

    let mut expected = app_body();
    expected["metadata"] = json!({ "user_id": USER });
    assert_eq!(allowed.body, expected);
    assert_eq!(allowed.model, "claude-haiku-5-5");
    assert!(!allowed.with_fallback_beta);
}

#[test]
fn sonnet_with_fallback_structured_output_and_text_blocks_passes() {
    let body = json!({
        "model": "claude-sonnet-5-5",
        "max_tokens": 16000,
        "system": [{ "type": "text", "text": "Rédige les notes." }],
        "messages": [
            { "role": "user", "content": [{ "type": "text", "text": "transcription" }] },
            { "role": "assistant", "content": "{" }
        ],
        "output_config": { "effort": "medium", "format": { "type": "json_schema", "schema": { "type": "object" } } },
        "fallbacks": "default"
    });

    let allowed = allowlist::check(body, Some(FALLBACK_BETA), USER).unwrap();

    assert!(allowed.with_fallback_beta);
    assert_eq!(allowed.body["fallbacks"], "default");
}

#[test]
fn only_our_two_models_pass() {
    for model in [
        "claude-opus-5-5",
        "claude-opus-4-8",
        "claude-sonnet-5",
        "claude-fable-5-2",
    ] {
        assert!(refused(with("model", json!(model))), "{model}");
    }
    assert!(refused(with("model", json!(42))));
    let mut no_model = app_body();
    no_model.as_object_mut().unwrap().remove("model");
    assert!(refused(no_model));
}

#[test]
fn max_tokens_is_capped_per_model() {
    assert!(!refused(with("max_tokens", json!(8000))));
    assert!(refused(with("max_tokens", json!(8001))));
    assert!(refused(with("max_tokens", json!(0))));
    assert!(refused(with("max_tokens", json!("1024"))));
    let mut sonnet = with("model", json!("claude-sonnet-5-5"));
    sonnet["max_tokens"] = json!(16000);
    assert!(!refused(sonnet.clone()));
    sonnet["max_tokens"] = json!(16001);
    assert!(refused(sonnet));
}

#[test]
fn tools_and_unknown_fields_are_refused() {
    for field in [
        "tools",
        "tool_choice",
        "temperature",
        "mcp_servers",
        "container",
        "service_tier",
    ] {
        assert!(refused(with(field, json!(true))), "{field}");
    }
}

#[test]
fn only_text_content_passes() {
    let image = json!([{ "role": "user", "content": [
        { "type": "image", "source": { "type": "base64", "media_type": "image/png", "data": "AAAA" } }
    ] }]);
    let tool_result =
        json!([{ "role": "user", "content": [{ "type": "tool_result", "tool_use_id": "x", "content": "y" }] }]);
    let document = json!([{ "role": "user", "content": [{ "type": "document", "source": { "type": "url", "url": "https://x" } }] }]);
    for messages in [image, tool_result, document, json!([]), json!("bonjour")] {
        assert!(refused(with("messages", messages.clone())), "{messages}");
    }
    assert!(refused(with("messages", json!([{ "role": "system", "content": "x" }]))));
    assert!(refused(with("system", json!([{ "type": "image", "source": {} }]))));
}

#[test]
fn output_config_allows_effort_and_a_json_schema_format_only() {
    assert!(refused(with("output_config", json!({ "format": { "type": "text" } }))));
    assert!(refused(with(
        "output_config",
        json!({ "effort": "low", "task_budget": 5 })
    )));
}

#[test]
fn fallbacks_and_beta_are_limited_to_the_server_side_fallback() {
    assert!(refused(with("fallbacks", json!([{ "model": "claude-fable-5-2" }]))));
    assert!(allowlist::check(app_body(), Some("interleaved-thinking-2025-05-14"), USER).is_err());
}

#[test]
fn an_answer_may_stream_and_nothing_else_than_true_or_false_asks_for_it() {
    assert!(!allowlist::check(app_body(), None, USER).unwrap().streams);
    assert!(
        !allowlist::check(with("stream", json!(false)), None, USER)
            .unwrap()
            .streams
    );
    let streamed = allowlist::check(with("stream", json!(true)), None, USER).unwrap();
    assert!(streamed.streams);
    assert_eq!(streamed.body["stream"], true);
    assert!(refused(with("stream", json!("true"))));
}

#[test]
fn a_text_block_may_be_kept_five_minutes_by_the_provider_never_an_hour() {
    let block = |cache: Value| {
        json!([{ "role": "user", "content": [
            { "type": "text", "text": "la réunion", "cache_control": cache }, { "type": "text", "text": "la question" }
        ] }])
    };
    assert!(!refused(with("messages", block(json!({ "type": "ephemeral" })))));
    assert!(refused(with(
        "messages",
        block(json!({ "type": "ephemeral", "ttl": "1h" }))
    )));
    assert!(refused(with("messages", block(json!("ephemeral")))));
}

const STREAM: &str = concat!(
    "event: message_start\n",
    r#"data: {"type":"message_start","message":{"model":"claude-sonnet-5-5","usage":{"input_tokens":100,"#,
    r#""cache_creation_input_tokens":400,"cache_read_input_tokens":2000,"output_tokens":1}}}"#,
    "\n\nevent: content_block_delta\n",
    r#"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"\"message_delta\" é"}}"#,
    "\n\nevent: message_delta\n",
    r#"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":34}}"#,
    "\n\n",
);

fn metered(stream: &str) -> TextUsage {
    let mut meter = StreamMeter::default();
    meter.read(stream.as_bytes());
    meter.usage().charge(&notes_request())
}

fn notes_request() -> AllowedRequest {
    let mut body = with("model", json!("claude-sonnet-5-5"));
    body["max_tokens"] = json!(16000);
    allowlist::check(body, None, USER).unwrap()
}

#[test]
fn the_tokens_of_a_streamed_answer_are_read_wherever_its_pieces_are_cut() {
    for size in [1, 7, 64, STREAM.len()] {
        let mut meter = StreamMeter::default();
        STREAM.as_bytes().chunks(size).for_each(|piece| meter.read(piece));
        let usage = meter.usage().charge(&notes_request());
        assert_eq!(usage.model.as_deref(), Some("claude-sonnet-5-5"), "pieces of {size}");
        assert_eq!(usage.output_tokens, Some(34));
        assert_eq!(usage.input_tokens, Some(2500));
        // (100 + 400 × 1,25 + 2000 ÷ 20) à 2 $ le million, 34 à 10 $.
        assert_eq!(usage.cost_microdollars, 700 * 2 + 34 * 10);
    }
}

#[test]
fn a_fallback_in_the_middle_of_an_answer_changes_the_model_and_its_price() {
    let switch = r#"data: {"type":"content_block_start","index":1,"content_block":{"type":"fallback","from":{"model":"claude-sonnet-5-5"},"to":{"model":"claude-sonnet-5"}}}"#;

    let usage = metered(&format!("{STREAM}{switch}\n\n"));

    assert_eq!(usage.model.as_deref(), Some("claude-sonnet-5"));
    assert_eq!(usage.cost_microdollars, (100 + 500 + 200) * 2 + 34 * 10);
}

#[test]
fn a_stream_cut_before_its_count_is_charged_all_it_could_have_written() {
    let cut = STREAM.split("event: message_delta").next().unwrap();

    let usage = metered(cut);

    assert_eq!(usage.input_tokens, Some(2500), "its prompt is known");
    assert_eq!(usage.output_tokens, Some(16000));
}

#[test]
fn an_answer_that_never_came_is_charged_an_estimate_of_its_prompt() {
    let request = notes_request();

    let usage = AnswerUsage::default().charge(&request);

    let body = request.body.to_string().len() as u64;
    assert_eq!(usage.input_tokens, Some(body.div_ceil(3)));
    assert_eq!(usage.output_tokens, Some(16000));
    assert_eq!(usage.model.as_deref(), Some("claude-sonnet-5-5"));
}

#[test]
fn every_attempt_behind_an_answer_is_charged() {
    let answer = json!({ "model": "claude-sonnet-5", "usage": {
        "input_tokens": 1000, "output_tokens": 100, "iterations": [
            { "type": "message", "model": "claude-sonnet-5-5", "input_tokens": 1000, "output_tokens": 50 },
            { "type": "fallback_message", "input_tokens": 1000, "output_tokens": 100 }
        ] } });

    let usage = AnswerUsage::of(answer.to_string().as_bytes()).charge(&notes_request());

    let refused_one = 1000 * 2 + 50 * 10;
    let answering_one = 1000 * 2 + 100 * 10;
    assert_eq!(usage.cost_microdollars, refused_one + answering_one);
}

#[test]
fn meeting_notes_being_written_never_hold_back_a_dictation() {
    let calls = InFlight::default();
    let account = uuid::Uuid::new_v4();
    let _notes = [(); 2].map(|()| calls.take(account, "claude-sonnet-5-5").unwrap());

    assert!(calls.take(account, "claude-sonnet-5-5").is_none());
    assert!(calls.take(account, "claude-haiku-5-5").is_some());
}

#[tokio::test]
async fn the_server_stops_only_after_its_last_text_call() {
    let calls = std::sync::Arc::new(InFlight::default());
    let slot = calls.take(uuid::Uuid::new_v4(), "claude-haiku-5-5").unwrap();
    let stopping = tokio::spawn({
        let calls = calls.clone();
        async move { calls.finished().await }
    });

    tokio::time::sleep(std::time::Duration::from_millis(250)).await;
    assert!(!stopping.is_finished(), "a call is still running");
    drop(slot);

    let stopped = tokio::time::timeout(std::time::Duration::from_secs(1), stopping).await;
    assert!(stopped.is_ok());
}
