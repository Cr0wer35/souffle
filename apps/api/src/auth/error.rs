use axum::extract::rejection::JsonRejection;

use crate::email::MailError;

/// Why a sign-in or account request is refused. `http::error` maps each case to a stable code.
#[derive(Debug, thiserror::Error)]
pub enum AuthError {
    #[error("invalid request: {0}")]
    InvalidRequest(String),
    /// Unknown or already used; for a code, also locked after too many wrong ones.
    #[error("this sign-in link is not valid")]
    InvalidLink,
    #[error("this sign-in link has expired")]
    ExpiredLink,
    #[error("wrong code")]
    InvalidCode,
    #[error("too many requests, try again later")]
    RateLimited,
    #[error("signed out")]
    SignedOut,
    #[error("the sign-in e-mail could not be sent: {0}")]
    MailUnavailable(#[from] MailError),
    #[error("database error: {0}")]
    Database(#[from] sqlx::Error),
}

impl From<JsonRejection> for AuthError {
    fn from(rejection: JsonRejection) -> Self {
        Self::InvalidRequest(rejection.body_text())
    }
}
