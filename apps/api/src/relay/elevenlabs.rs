//! Single-use ElevenLabs tokens for realtime transcription (`realtime_scribe`): valid 15 minutes, consumed on
//! connection, the session closed by ElevenLabs after `max_session_duration_seconds`.

use std::time::Duration;

use reqwest::header::CONTENT_LENGTH;
use serde::Deserialize;

use super::error::UpstreamFailure;

const PROVIDER: &str = "ElevenLabs";
pub const TOKEN_LIFETIME: Duration = Duration::from_secs(15 * 60);

pub struct ElevenLabs {
    client: reqwest::Client,
    base_url: String,
    api_key: Option<String>,
}

impl ElevenLabs {
    pub fn new(base_url: String, api_key: Option<String>) -> Result<Self, reqwest::Error> {
        let client = reqwest::Client::builder().timeout(Duration::from_secs(10)).build()?;
        Ok(Self {
            client,
            base_url,
            api_key,
        })
    }

    pub async fn mint_realtime_token(&self, max_seconds: u32) -> Result<String, UpstreamFailure> {
        let api_key = self.api_key.as_deref().ok_or(UpstreamFailure::MissingKey(PROVIDER))?;
        let url = format!(
            "{}/v1/single-use-token/realtime_scribe?max_session_duration_seconds={max_seconds}",
            self.base_url
        );
        let response = self
            .client
            .post(url)
            .header("xi-api-key", api_key)
            // Rien à envoyer, mais il faut le dire : sans longueur, ElevenLabs répond 411.
            .header(CONTENT_LENGTH, 0)
            .send()
            .await
            .map_err(|_| UpstreamFailure::Unreachable(PROVIDER))?;
        let status = response.status();
        if !status.is_success() {
            return Err(UpstreamFailure::Refused(PROVIDER, status));
        }
        let minted: Minted = response
            .json()
            .await
            .map_err(|_| UpstreamFailure::Unreachable(PROVIDER))?;
        Ok(minted.token)
    }
}

#[derive(Deserialize)]
struct Minted {
    token: String,
}
