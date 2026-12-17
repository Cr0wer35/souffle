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
        reply_to: None,
    }
}

/// For the back office: the code alone, since the link opens the Mac app.
pub fn admin_code_email(to: &str, code: &str) -> Email {
    let after = "Valable 15 minutes, une seule fois, dans la page qui l’a demandé. Vous n’avez rien demandé\u{a0}? Ignorez cet e-mail.";
    Email {
        to: to.to_owned(),
        subject: "Votre code pour le back-office de Souffle".to_owned(),
        html: format!(
            "<p>Votre code\u{a0}:</p><p style=\"font-size:28px;font-weight:700;letter-spacing:4px\">{code}</p><p>{after}</p>"
        ),
        text: format!("Votre code :\n{code}\n\n{after}\n"),
        reply_to: None,
    }
}
