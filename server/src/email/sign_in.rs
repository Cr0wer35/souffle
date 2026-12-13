//! The sign-in e-mail, in French: a link for this Mac, the same sign-in as a code for another device.

use super::Email;

const SUBJECT: &str = "Votre lien de connexion à Souffle";
const HTML: &str = include_str!("templates/sign_in.html");
const TEXT: &str = include_str!("templates/sign_in.txt");

/// `link` and `code` are built by the server (hex token, digits): nothing in them needs escaping.
pub fn sign_in_email(to: &str, link: &str, code: &str) -> Email {
    let fill = |template: &str| template.replace("{{link}}", link).replace("{{code}}", code);
    Email {
        to: to.to_owned(),
        subject: SUBJECT.to_owned(),
        html: fill(HTML),
        text: fill(TEXT),
    }
}
