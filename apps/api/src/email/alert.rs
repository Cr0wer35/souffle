//! A few plain words for the admins.

use super::Email;

/// `subject` and `text` are ours: nothing in them needs escaping.
pub fn alert_email(to: &str, subject: &str, text: &str) -> Email {
    Email {
        to: to.to_owned(),
        subject: subject.to_owned(),
        html: format!("<p>{text}</p>"),
        text: text.to_owned(),
        reply_to: None,
    }
}
