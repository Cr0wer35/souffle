//! « Souffle sur Windows »: the e-mail that confirms the address, with the link to leave that every such e-mail carries.

use super::Email;

const SUBJECT: &str = "Confirmez pour être prévenu de Souffle sur Windows";
const HTML: &str = include_str!("templates/windows.html");
const TEXT: &str = include_str!("templates/windows.txt");

/// `confirm` and `leave` are built by the server (hex tokens): nothing in them needs escaping.
pub fn confirm_email(to: &str, confirm: &str, leave: &str) -> Email {
    let fill = |template: &str| template.replace("{{confirm}}", confirm).replace("{{leave}}", leave);
    Email {
        to: to.to_owned(),
        subject: SUBJECT.to_owned(),
        html: fill(HTML),
        text: fill(TEXT),
        reply_to: None,
    }
}
