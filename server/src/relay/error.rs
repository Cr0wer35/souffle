use axum::extract::rejection::JsonRejection;
use reqwest::StatusCode;

use crate::usage::quota::Refusal;

/// Why a provider call did not give an answer. Logged by kind and status only, never with a body.
#[derive(Debug, thiserror::Error)]
pub enum UpstreamFailure {
    #[error("{0}: no API key configured")]
    MissingKey(&'static str),
    #[error("{0}: unreachable or timed out")]
    Unreachable(&'static str),
    #[error("{0}: answered {1}")]
    Refused(&'static str, StatusCode),
}

impl UpstreamFailure {
    /// The provider judged the request itself wrong (as opposed to being down, saturated or misconfigured).
    pub fn is_bad_request(&self) -> bool {
        matches!(
            self,
            Self::Refused(_, status) if matches!(status.as_u16(), 400 | 404 | 413 | 422)
        )
    }
}

/// Why a relay request is refused. `http::error` maps each case to a stable code; an upstream 401, 403 or 429
/// never reaches the app as is.
#[derive(Debug, thiserror::Error)]
pub enum RelayError {
    #[error("invalid request: {0}")]
    InvalidRequest(String),
    #[error("provider unavailable: {0}")]
    UpstreamUnavailable(UpstreamFailure),
    #[error("too many text calls running for this account")]
    TooManyCalls,
    #[error("refused by the plan or today's allowance: {0:?}")]
    Refused(Refusal),
    #[error("database error: {0}")]
    Database(#[from] sqlx::Error),
}

impl From<UpstreamFailure> for RelayError {
    fn from(failure: UpstreamFailure) -> Self {
        if failure.is_bad_request() {
            Self::InvalidRequest(failure.to_string())
        } else {
            Self::UpstreamUnavailable(failure)
        }
    }
}

impl From<JsonRejection> for RelayError {
    fn from(rejection: JsonRejection) -> Self {
        Self::InvalidRequest(rejection.body_text())
    }
}
