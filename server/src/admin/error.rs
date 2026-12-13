use crate::auth::error::AuthError;

/// Why an admin request is refused. `http::error` maps each case to a stable code.
#[derive(Debug, thiserror::Error)]
pub enum AdminError {
    #[error(transparent)]
    Auth(#[from] AuthError),
    #[error("this account is not an admin")]
    Forbidden,
    #[error("invalid request: {0}")]
    InvalidRequest(String),
    #[error("database error: {0}")]
    Database(#[from] sqlx::Error),
}
