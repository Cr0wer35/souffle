//! Forwards an allowlisted Messages API body to Anthropic with Souffle's key.

use std::time::Duration;

use axum::body::Bytes;
use tokio::time::{Instant, timeout_at};

use super::allowlist::{AllowedRequest, FALLBACK_BETA};
use super::error::UpstreamFailure;

const PROVIDER: &str = "Anthropic";
/// Set by the server, whatever the app sends.
pub const API_VERSION: &str = "2026-10-21";

/// How long the provider may keep us waiting.
#[derive(Debug, Clone, Copy)]
pub struct Patience {
    /// For a whole answer, or for the first byte of a streamed one. Meeting notes take up to 120 s; Caddy waits a little
    /// longer than this.
    pub answer: Duration,
    /// Between two pieces of a streamed answer, however long it is in all.
    pub silence: Duration,
}

impl Default for Patience {
    fn default() -> Self {
        Self {
            answer: Duration::from_secs(150),
            silence: Duration::from_secs(60),
        }
    }
}

pub struct Anthropic {
    client: reqwest::Client,
    base_url: String,
    api_key: Option<String>,
    patience: Patience,
}

impl Anthropic {
    pub fn new(base_url: String, api_key: Option<String>, patience: Patience) -> Result<Self, reqwest::Error> {
        let client = reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(10))
            .build()?;
        Ok(Self {
            client,
            base_url,
            api_key,
            patience,
        })
    }

    /// Anthropic's whole body on success.
    pub async fn forward(&self, request: &AllowedRequest) -> Result<Bytes, UpstreamFailure> {
        let deadline = Instant::now() + self.patience.answer;
        let answer = self.send(request, deadline).await?;
        match timeout_at(deadline, answer.bytes()).await {
            Ok(Ok(body)) => Ok(body),
            Ok(Err(_)) | Err(_) => Err(UpstreamFailure::Unfinished(PROVIDER)),
        }
    }

    /// The answer once accepted, its body still to be read; on failure only its status, never its body.
    pub async fn open(&self, request: &AllowedRequest) -> Result<StreamedAnswer, UpstreamFailure> {
        let response = self.send(request, Instant::now() + self.patience.answer).await?;
        Ok(StreamedAnswer {
            response,
            silence: self.patience.silence,
        })
    }

    async fn send(&self, request: &AllowedRequest, deadline: Instant) -> Result<reqwest::Response, UpstreamFailure> {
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
        let response = match timeout_at(deadline, call.send()).await {
            Ok(Ok(response)) => response,
            Ok(Err(error)) if error.is_connect() => return Err(UpstreamFailure::Unreachable(PROVIDER)),
            Ok(Err(_)) | Err(_) => return Err(UpstreamFailure::Unfinished(PROVIDER)),
        };
        let status = response.status();
        if !status.is_success() {
            return Err(UpstreamFailure::Refused(PROVIDER, status));
        }
        Ok(response)
    }
}

pub struct StreamedAnswer {
    response: reqwest::Response,
    silence: Duration,
}

impl StreamedAnswer {
    /// `None` at the end; an error when the connection broke or went silent.
    pub async fn piece(&mut self) -> Result<Option<Bytes>, UpstreamFailure> {
        match tokio::time::timeout(self.silence, self.response.chunk()).await {
            Ok(Ok(piece)) => Ok(piece),
            Ok(Err(_)) | Err(_) => Err(UpstreamFailure::Unfinished(PROVIDER)),
        }
    }
}
