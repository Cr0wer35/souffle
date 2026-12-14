//! Forwards an allowlisted Messages API body to Anthropic with Souffle's key.

use std::time::Duration;

use axum::body::Bytes;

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

    /// Anthropic's whole body on success.
    pub async fn forward(&self, request: &AllowedRequest) -> Result<Bytes, UpstreamFailure> {
        let answer = self.open(request).await?.bytes().await;
        answer.map_err(|_| UpstreamFailure::Unreachable(PROVIDER))
    }

    /// The answer once accepted, its body still to be read; on failure only its status, never its body.
    pub async fn open(&self, request: &AllowedRequest) -> Result<reqwest::Response, UpstreamFailure> {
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
        Ok(response)
    }
}
