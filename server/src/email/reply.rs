//! Our answer to a feedback, written in the back office: the answer, then what the person wrote, quoted.
//! Both texts come from people: the HTML part escapes them.

use super::Email;

const SUBJECT: &str = "Votre avis sur Souffle";
const QUOTED: &str = "Vous nous aviez écrit\u{a0}:";
const DICTATION: &str = "En réponse à la dictée fausse que vous nous avez signalée.";

/// `theirs` is None for a reported dictation: what was said is never quoted in an answer.
pub fn reply_email(to: &str, reply_to: Option<&str>, body: &str, theirs: Option<&str>) -> Email {
    let (text_after, html_after) = match theirs {
        Some(theirs) => {
            let quoted: Vec<String> = theirs.lines().map(|line| format!("> {line}")).collect();
            (
                format!("{QUOTED}\n{}", quoted.join("\n")),
                format!(
                    "<p>{QUOTED}</p><blockquote style=\"margin:0;padding-left:12px;border-left:3px solid #d4d4d4;color:#525252\">{}</blockquote>",
                    lines(theirs)
                ),
            )
        }
        None => (DICTATION.to_owned(), format!("<p>{DICTATION}</p>")),
    };
    Email {
        to: to.to_owned(),
        subject: SUBJECT.to_owned(),
        html: format!("<p>{}</p>{html_after}", lines(body)),
        text: format!("{body}\n\n{text_after}\n"),
        reply_to: reply_to.map(str::to_owned),
    }
}

/// Text as HTML: escaped, its line breaks kept.
fn lines(text: &str) -> String {
    escape(text).replace("\r\n", "\n").replace('\n', "<br>")
}

fn escape(text: &str) -> String {
    let mut escaped = String::with_capacity(text.len());
    for character in text.chars() {
        match character {
            '&' => escaped.push_str("&amp;"),
            '<' => escaped.push_str("&lt;"),
            '>' => escaped.push_str("&gt;"),
            '"' => escaped.push_str("&quot;"),
            '\'' => escaped.push_str("&#39;"),
            other => escaped.push(other),
        }
    }
    escaped
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_people_wrote_is_text_in_the_html() {
        let email = reply_email(
            "a@example.fr",
            None,
            "Merci <b>",
            Some("<img src=x onerror=alert(1)>\n\"l'été\" & co"),
        );
        assert!(email.html.contains("Merci &lt;b&gt;"), "{}", email.html);
        assert!(
            email
                .html
                .contains("&lt;img src=x onerror=alert(1)&gt;<br>&quot;l&#39;été&quot; &amp; co")
        );
        assert!(!email.html.contains("<img") && !email.html.contains("<b>"));
        assert_eq!(email.reply_to, None);
    }
}
