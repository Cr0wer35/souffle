use crate::auth::error::AuthError;

/// Why an admin request is refused. `http::error` maps each case to a stable code.
#[derive(Debug, thiserror::Error)]
pub enum AdminError {
    #[error(transparent)]
    Auth(#[from] AuthError),
    #[error("not an admin, or not from the back office")]
    Forbidden,
    #[error("no such thing")]
    NotFound,
    #[error("invalid request: {0}")]
    InvalidRequest(String),
    #[error("database error: {0}")]
    Database(#[from] sqlx::Error),
}
