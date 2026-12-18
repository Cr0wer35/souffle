//! Outgoing e-mail: one `Mailer` trait, Brevo in production, the console for local runs.

pub mod alert;
pub mod billing;
pub mod brevo;
pub mod console;
pub mod french;
pub mod invitation;
mod letter;
pub mod reply;
pub mod sign_in;
pub mod windows;

use async_trait::async_trait;

#[derive(Debug, Clone)]
pub struct Email {
    pub to: String,
    pub subject: String,
    pub html: String,
    pub text: String,
    /// Where an answer goes, when it is not the sender: a human's address.
    pub reply_to: Option<String>,
}

#[derive(Debug, thiserror::Error)]
pub enum MailError {
    #[error("mail provider unreachable")]
    Unreachable,
    #[error("mail provider refused the message with status {0}")]
    Refused(u16),
}

#[async_trait]
pub trait Mailer: Send + Sync {
    async fn send(&self, email: &Email) -> Result<(), MailError>;
}
