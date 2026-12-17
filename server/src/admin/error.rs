use crate::auth::error::AuthError;
use crate::email::MailError;

/// Why an admin request is refused. `http::error` maps each case to a stable code.
#[derive(Debug, thiserror::Error)]
pub enum AdminError {
    #[error(transparent)]
    Auth(#[from] AuthError),
    #[error("not an admin, or not from the back office")]
    Forbidden,
    #[error("no such thing")]
    NotFound,
    /// A feedback sent without an account: no address to answer.
    #[error("this feedback has no address to answer")]
    NoAddress,
    #[error("the e-mail could not be sent: {0}")]
    Mail(#[from] MailError),
    #[error("invalid request: {0}")]
    InvalidRequest(String),
    #[error("database error: {0}")]
    Database(#[from] sqlx::Error),
}
