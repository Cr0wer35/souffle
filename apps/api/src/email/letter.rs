//! One look for our longer e-mails: the same lines as a page and as plain text.

use super::Email;

pub enum Line {
    Text(String),
    /// In a frame of its own: what must be seen first.
    Framed(String),
    Button {
        label: &'static str,
        url: String,
    },
}

const PARAGRAPH: &str = "margin:0 0 16px;font-size:16px;line-height:1.5;";
const FRAME: &str = "margin:0 0 16px;padding:14px 16px;border:2px solid #141414;border-radius:10px;font-size:16px;line-height:1.5;font-weight:600;";
const BUTTON: &str = "display:inline-block;padding:12px 24px;border-radius:10px;background:#141414;color:#ffffff;font-size:16px;font-weight:600;text-decoration:none;";

/// Everything is written by us, dates, amounts and links included: nothing needs escaping.
pub fn letter(to: &str, subject: &str, lines: &[Line]) -> Email {
    let html: String = lines.iter().map(Line::html).collect();
    let text: Vec<String> = lines.iter().map(Line::text).collect();
    Email {
        to: to.to_owned(),
        subject: subject.to_owned(),
        html: include_str!("templates/letter.html")
            .replace("{{subject}}", subject)
            .replace("{{lines}}", &html),
        text: format!("Bonjour,\n\n{}\n", text.join("\n\n")),
        reply_to: None,
    }
}

impl Line {
    fn html(&self) -> String {
        match self {
            Self::Text(text) => format!("<p style=\"{PARAGRAPH}\">{text}</p>\n"),
            Self::Framed(text) => format!("<p style=\"{FRAME}\">{text}</p>\n"),
            Self::Button { label, url } => {
                format!(
                    "<p style=\"{PARAGRAPH}text-align:center;\"><a href=\"{url}\" style=\"{BUTTON}\">{label}</a></p>\n"
                )
            }
        }
    }

    fn text(&self) -> String {
        match self {
            Self::Text(text) => text.clone(),
            Self::Framed(text) => format!("*** {text} ***"),
            Self::Button { label, url } => format!("{label}\u{a0}:\n{url}"),
        }
    }
}
