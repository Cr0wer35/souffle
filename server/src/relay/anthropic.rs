//! Forwards an allowlisted Messages API body to Anthropic with Souffle's key.

use std::time::Duration;

use axum::body::Bytes;
use serde::Deserialize;

use super::allowlist::{AllowedRequest, FALLBACK_BETA};
use super::error::UpstreamFailure;

const PROVIDER: &str = "Anthropic";
/// Set by the server, whatever the app sends.
pub const API_VERSION: &str = "2026-10-21";
/// Meeting notes may take up to 120 s; Caddy waits a little longer than this.
const TIMEOUT: Duration = Duration::from_secs(150);

pub struct Anthropic {
    client: reqwest::Client,
    base_url: String,
    api_key: Option<String>,
}

impl Anthropic {
    pub fn new(base_url: String, api_key: Option<String>) -> Result<Self, reqwest::Error> {
        let client = reqwest::Client::builder().timeout(TIMEOUT).build()?;
        Ok(Self {
            client,
            base_url,
            api_key,
        })
    }

    /// Anthropic's body on success; on failure only its status, never its body.
    pub async fn forward(&self, request: &AllowedRequest) -> Result<Bytes, UpstreamFailure> {
        let api_key = self.api_key.as_deref().ok_or(UpstreamFailure::MissingKey(PROVIDER))?;
        let mut call = self
            .client
            .post(format!("{}/v1/messages", self.base_url))
            .header("x-api-key", api_key)
            .header("anthropic-version", API_VERSION)
            .json(&request.body);
        if request.with_fallback_beta {
            call = call.header("anthropic-beta", FALLBACK_BETA);
        }
        let response = call.send().await.map_err(|_| UpstreamFailure::Unreachable(PROVIDER))?;
        let status = response.status();
        if !status.is_success() {
            return Err(UpstreamFailure::Refused(PROVIDER, status));
        }
        response
            .bytes()
            .await
            .map_err(|_| UpstreamFailure::Unreachable(PROVIDER))
    }
}

/// What the quota needs from an answer: the model that actually answered (fallbacks may change it) and tokens.
#[derive(Debug, Default, Deserialize)]
pub struct AnswerUsage {
    pub model: Option<String>,
    #[serde(default)]
    pub usage: Tokens,
}

#[derive(Debug, Default, Deserialize)]
pub struct Tokens {
    pub input_tokens: Option<i32>,
    pub output_tokens: Option<i32>,
}

impl AnswerUsage {
    pub fn of(answer: &[u8]) -> Self {
        serde_json::from_slice(answer).unwrap_or_default()
    }
}
