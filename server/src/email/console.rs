//! Local runs only: prints the e-mail on stdout instead of sending it.
//! Never used in production (`SOUFFLE_MAILER=brevo`): the printed text holds a live sign-in link.

use async_trait::async_trait;

use super::{Email, MailError, Mailer};

pub struct ConsoleMailer;

#[async_trait]
impl Mailer for ConsoleMailer {
    async fn send(&self, email: &Email) -> Result<(), MailError> {
        let reply_to = email
            .reply_to
            .as_deref()
            .map(|address| format!("Reply-To: {address}\n"))
            .unwrap_or_default();
        println!(
            "--- e-mail to {} ---\n{reply_to}{}\n{}\n--- end of e-mail ---",
            email.to, email.subject, email.text
        );
        Ok(())
    }
}
