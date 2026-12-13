//! Local runs only: prints the e-mail on stdout instead of sending it.
//! Never used in production (`SOUFFLE_MAILER=brevo`): the printed text holds a live sign-in link.

use async_trait::async_trait;

use super::{Email, MailError, Mailer};

pub struct ConsoleMailer;

#[async_trait]
impl Mailer for ConsoleMailer {
    async fn send(&self, email: &Email) -> Result<(), MailError> {
        println!(
            "--- e-mail to {} ---\n{}\n{}\n--- end of e-mail ---",
            email.to, email.subject, email.text
        );
        Ok(())
    }
}
