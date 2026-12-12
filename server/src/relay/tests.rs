//! The allowlist: what may leave for Anthropic with Souffle's key.

use serde_json::{Value, json};

use super::allowlist::{self, FALLBACK_BETA};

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
        "stream",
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
