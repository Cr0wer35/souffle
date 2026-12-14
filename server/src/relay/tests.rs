//! The allowlist: what may leave for Anthropic with Souffle's key.

use serde_json::{Value, json};

use super::allowlist::{self, FALLBACK_BETA};
use super::answer_usage::{AnswerUsage, StreamMeter};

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
fn opus_with_fallback_structured_output_and_text_blocks_passes() {
    let body = json!({
        "model": "claude-opus-5-5",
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
    assert!(refused(with("model", json!("claude-fable-5-2"))));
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
    let mut opus = with("model", json!("claude-opus-5-5"));
    opus["max_tokens"] = json!(16000);
    assert!(!refused(opus.clone()));
    opus["max_tokens"] = json!(16001);
    assert!(refused(opus));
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
    r#"data: {"type":"message_start","message":{"model":"claude-opus-5-5","usage":{"input_tokens":100,"#,
    r#""cache_creation_input_tokens":400,"cache_read_input_tokens":2000,"output_tokens":1}}}"#,
    "\n\nevent: content_block_delta\n",
    r#"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"\"message_delta\" é"}}"#,
    "\n\nevent: message_delta\n",
    r#"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":34}}"#,
    "\n\n",
);

#[test]
fn the_tokens_of_a_streamed_answer_are_read_wherever_its_pieces_are_cut() {
    for size in [1, 7, 64, STREAM.len()] {
        let mut meter = StreamMeter::default();
        STREAM.as_bytes().chunks(size).for_each(|piece| meter.read(piece));
        let usage = meter.usage();
        assert_eq!(usage.model.as_deref(), Some("claude-opus-5-5"), "pieces of {size}");
        assert_eq!(usage.usage.output_tokens, Some(34));
        // 100 + 400 × 1,25 + 2000 ÷ 20.
        assert_eq!(usage.billed_input(), Some(700));
    }
}

#[test]
fn a_fallback_in_the_middle_of_an_answer_changes_the_model_recorded() {
    let switch = r#"data: {"type":"content_block_start","index":1,"content_block":{"type":"fallback","from":{"model":"claude-opus-5-5"},"to":{"model":"claude-opus-5"}}}"#;
    let mut meter = StreamMeter::default();
    meter.read(STREAM.as_bytes());
    meter.read(format!("{switch}\n\n").as_bytes());
    assert_eq!(meter.usage().model.as_deref(), Some("claude-opus-5"));
}

#[test]
fn an_answer_without_cache_is_billed_as_before() {
    let answer = json!({ "model": "claude-haiku-5-5", "usage": { "input_tokens": 120, "output_tokens": 34 } });
    assert_eq!(AnswerUsage::of(answer.to_string().as_bytes()).billed_input(), Some(120));
    assert_eq!(AnswerUsage::default().billed_input(), None);
}
