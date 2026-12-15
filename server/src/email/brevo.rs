//! Brevo transactional e-mail (`POST /v3/smtp/email`), data hosted in the EU.

use std::time::Duration;

use async_trait::async_trait;
use serde::Serialize;

use super::{Email, MailError, Mailer};

const ENDPOINT: &str = "https://api.brevo.com/v3/smtp/email";

pub struct BrevoMailer {
    client: reqwest::Client,
    api_key: String,
    sender: Contact,
}

#[derive(Serialize)]
struct Contact {
    email: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    name: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SendRequest<'a> {
    sender: &'a Contact,
    to: [Contact; 1],
    subject: &'a str,
    html_content: &'a str,
    text_content: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    reply_to: Option<Contact>,
}

impl BrevoMailer {
    pub fn new(api_key: String, sender_email: String, sender_name: String) -> Result<Self, reqwest::Error> {
        let client = reqwest::Client::builder().timeout(Duration::from_secs(10)).build()?;
        let sender = Contact {
            email: sender_email,
            name: Some(sender_name),
        };
        Ok(Self {
            client,
            api_key,
            sender,
        })
    }
}

#[async_trait]
impl Mailer for BrevoMailer {
    async fn send(&self, email: &Email) -> Result<(), MailError> {
        let body = SendRequest {
            sender: &self.sender,
            to: [Contact {
                email: email.to.clone(),
                name: None,
            }],
            subject: &email.subject,
            html_content: &email.html,
            text_content: &email.text,
            reply_to: email.reply_to.clone().map(|email| Contact { email, name: None }),
        };
        let response = self
            .client
            .post(ENDPOINT)
            .header("api-key", &self.api_key)
            .json(&body)
            .send()
            .await
            .map_err(|_| MailError::Unreachable)?;
        // Brevo's error body may echo the recipient: only the status is kept.
        let status = response.status();
        if status.is_success() {
            Ok(())
        } else {
            Err(MailError::Refused(status.as_u16()))
        }
    }
}
