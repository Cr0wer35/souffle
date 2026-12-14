//! What the relay accepts to send to Anthropic with Souffle's key: the two models, capped `max_tokens`, text only,
//! no tools. Anything else is `invalid_request`: abuse is bounded by this list and by the quota, not by the prompt.

use serde_json::{Map, Value, json};

/// Largest `/v1/messages` body: the notes of a 3-hour meeting (about 30 000 words with the schema) weigh about
/// 220 KB. A larger body is `invalid_request` and never reaches the provider; it also bounds the input cost.
pub const MAX_BODY_BYTES: usize = 512 * 1024;

/// The only `anthropic-beta` value forwarded.
pub const FALLBACK_BETA: &str = "server-side-fallback-2026-07-01";

/// Allowed models and their `max_tokens` cap.
pub const MODELS: [(&str, u64); 2] = [("claude-haiku-5-5", 8_000), ("claude-sonnet-5-5", 16_000)];

/// A body ready to forward: only allowed fields, `metadata` rewritten.
#[derive(Debug)]
pub struct AllowedRequest {
    pub model: String,
    pub max_tokens: u64,
    pub body: Value,
    pub with_fallback_beta: bool,
    /// The answer is wanted as it is written.
    pub streams: bool,
}

/// `user_id` is the opaque id written in `metadata` (the account id, never the e-mail).
pub fn check(body: Value, beta_header: Option<&str>, user_id: &str) -> Result<AllowedRequest, String> {
    let with_fallback_beta = match beta_header {
        None => false,
        Some(FALLBACK_BETA) => true,
        Some(other) => return Err(format!("anthropic-beta {other} is not allowed")),
    };
    let Value::Object(mut fields) = body else {
        return Err("the body must be a JSON object".to_owned());
    };
    if let Some(field) = fields.keys().find(|field| !ALLOWED_FIELDS.contains(&field.as_str())) {
        return Err(format!("field {field} is not allowed"));
    }
    let (model, max_tokens) = check_model(&fields)?;
    check_text_messages(fields.get("messages"))?;
    if let Some(system) = fields.get("system") {
        check_text_content(system).map_err(|reason| format!("system: {reason}"))?;
    }
    if let Some(output_config) = fields.get("output_config") {
        check_output_config(output_config)?;
    }
    if fields.get("thinking").is_some_and(|thinking| !thinking.is_object()) {
        return Err("thinking must be an object".to_owned());
    }
    if fields.get("fallbacks").is_some_and(|fallbacks| fallbacks != "default") {
        return Err("fallbacks may only be \"default\"".to_owned());
    }
    let streams = match fields.get("stream") {
        None => false,
        Some(stream) => stream.as_bool().ok_or("stream must be true or false")?,
    };
    fields.insert("metadata".to_owned(), json!({ "user_id": user_id }));
    Ok(AllowedRequest {
        model,
        max_tokens,
        body: Value::Object(fields),
        with_fallback_beta,
        streams,
    })
}

const ALLOWED_FIELDS: [&str; 9] = [
    "model",
    "max_tokens",
    "system",
    "messages",
    "output_config",
    "thinking",
    "fallbacks",
    "metadata",
    "stream",
];

/// The model, and the most it may write.
fn check_model(fields: &Map<String, Value>) -> Result<(String, u64), String> {
    let model = fields.get("model").and_then(Value::as_str).ok_or("model is missing")?;
    let (_, cap) = MODELS
        .iter()
        .find(|(name, _)| *name == model)
        .ok_or_else(|| format!("model {model} is not allowed"))?;
    let max_tokens = fields
        .get("max_tokens")
        .and_then(Value::as_u64)
        .ok_or("max_tokens must be a positive integer")?;
    if max_tokens == 0 || max_tokens > *cap {
        return Err(format!("max_tokens must be between 1 and {cap} for {model}"));
    }
    Ok((model.to_owned(), max_tokens))
}

/// A non-empty list of `user` and `assistant` turns, text only.
fn check_text_messages(messages: Option<&Value>) -> Result<(), String> {
    let messages = messages.and_then(Value::as_array).filter(|list| !list.is_empty());
    let messages = messages.ok_or("messages must be a non-empty list")?;
    for message in messages {
        let fields = message.as_object().ok_or("each message must be an object")?;
        if fields.keys().any(|key| key != "role" && key != "content") {
            return Err("a message may only have role and content".to_owned());
        }
        if !matches!(fields.get("role").and_then(Value::as_str), Some("user" | "assistant")) {
            return Err("a message role must be user or assistant".to_owned());
        }
        let content = fields.get("content").ok_or("a message needs content")?;
        check_text_content(content).map_err(|reason| format!("messages: {reason}"))?;
    }
    Ok(())
}

/// A string, or a list of `{type: "text", text}` blocks, kept in the provider's five-minute cache or not: no image, document, tool use or tool result.
fn check_text_content(content: &Value) -> Result<(), String> {
    match content {
        Value::String(_) => Ok(()),
        Value::Array(blocks) if blocks.iter().all(is_text_block) => Ok(()),
        _ => Err("only text content is allowed".to_owned()),
    }
}

fn is_text_block(block: &Value) -> bool {
    let Some(fields) = block.as_object() else { return false };
    fields.get("type").and_then(Value::as_str) == Some("text")
        && fields.get("text").is_some_and(Value::is_string)
        && fields
            .get("cache_control")
            .is_none_or(|cache| *cache == json!({ "type": "ephemeral" }))
        && fields
            .keys()
            .all(|key| ["type", "text", "cache_control"].contains(&key.as_str()))
}

/// `effort`, and `format` of type `json_schema` only.
fn check_output_config(output_config: &Value) -> Result<(), String> {
    let fields = output_config.as_object().ok_or("output_config must be an object")?;
    if fields.keys().any(|key| key != "effort" && key != "format") {
        return Err("output_config may only have effort and format".to_owned());
    }
    if fields.get("effort").is_some_and(|effort| !effort.is_string()) {
        return Err("output_config.effort must be text".to_owned());
    }
    match fields.get("format") {
        None => Ok(()),
        Some(format) if format.get("type").and_then(Value::as_str) == Some("json_schema") => Ok(()),
        Some(_) => Err("output_config.format must be of type json_schema".to_owned()),
    }
}
