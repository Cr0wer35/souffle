//! The one error shape of the API: `{code, message}` with `code` from a closed list.
//! The app maps each code to a French sentence once (`SouffleAPIError`); `message` is for developers.

use axum::Json;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use serde::Serialize;

use crate::auth::error::AuthError;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorCode {
    InvalidRequest,
    InvalidLink,
    ExpiredLink,
    InvalidCode,
    RateLimited,
    SignedOut,
    UpgradeRequired,
    UpstreamUnavailable,
    Internal,
}

impl ErrorCode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::InvalidRequest => "invalid_request",
            Self::InvalidLink => "invalid_link",
            Self::ExpiredLink => "expired_link",
            Self::InvalidCode => "invalid_code",
            Self::RateLimited => "rate_limited",
            Self::SignedOut => "signed_out",
            Self::UpgradeRequired => "upgrade_required",
            Self::UpstreamUnavailable => "upstream_unavailable",
            Self::Internal => "internal",
        }
    }

    fn status(self) -> StatusCode {
        match self {
            Self::InvalidRequest | Self::InvalidLink | Self::ExpiredLink | Self::InvalidCode => StatusCode::BAD_REQUEST,
            Self::RateLimited => StatusCode::TOO_MANY_REQUESTS,
            Self::SignedOut => StatusCode::UNAUTHORIZED,
            Self::UpgradeRequired => StatusCode::UPGRADE_REQUIRED,
            Self::UpstreamUnavailable => StatusCode::SERVICE_UNAVAILABLE,
            Self::Internal => StatusCode::INTERNAL_SERVER_ERROR,
        }
    }
}

#[derive(Debug)]
pub struct ApiError {
    pub code: ErrorCode,
    pub message: String,
}

impl ApiError {
    pub fn new(code: ErrorCode, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
        }
    }
}

#[derive(Serialize)]
struct ErrorBody<'a> {
    code: &'static str,
    message: &'a str,
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let body = ErrorBody {
            code: self.code.as_str(),
            message: &self.message,
        };
        (self.code.status(), Json(body)).into_response()
    }
}

impl From<AuthError> for ApiError {
    fn from(error: AuthError) -> Self {
        let code = match &error {
            AuthError::InvalidRequest(_) => ErrorCode::InvalidRequest,
            AuthError::InvalidLink => ErrorCode::InvalidLink,
            AuthError::ExpiredLink => ErrorCode::ExpiredLink,
            AuthError::InvalidCode => ErrorCode::InvalidCode,
            AuthError::RateLimited => ErrorCode::RateLimited,
            AuthError::SignedOut => ErrorCode::SignedOut,
            AuthError::MailUnavailable(_) => ErrorCode::UpstreamUnavailable,
            AuthError::Database(_) => ErrorCode::Internal,
        };
        if !matches!(code, ErrorCode::Internal | ErrorCode::UpstreamUnavailable) {
            return Self::new(code, error.to_string());
        }
        // Le détail reste dans le journal (ni adresse, ni jeton, ni code), pas dans la réponse.
        tracing::error!(error = %error, "request failed");
        let message = if code == ErrorCode::Internal {
            "internal error"
        } else {
            "the e-mail service is unavailable"
        };
        Self::new(code, message)
    }
}

impl IntoResponse for AuthError {
    fn into_response(self) -> Response {
        ApiError::from(self).into_response()
    }
}
