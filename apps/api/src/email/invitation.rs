//! An invitation: what goes at once to the address the friend gave.

use super::Email;
use super::letter::{Line, letter};

/// Sent to the address as typed: a mistyped one gets nothing, and the friend sees it.
pub fn invitation_email(to: &str, site_url: &str) -> Email {
    let lines = [
        Line::Text("Mathis vous offre trois mois de Souffle.".to_owned()),
        Line::Text(
            "Installez l’app avec la ligne ci-dessous, puis connectez-vous avec cette adresse. Vos trois mois démarrent à \
             ce moment-là."
                .to_owned(),
        ),
        Line::Framed(install_line(site_url)),
        Line::Text("Si vous n’avez rien demandé, ignorez ce message.".to_owned()),
    ];
    letter(to, "Vos trois mois de Souffle", &lines)
}

/// The site's own (`apps/web/src/components/installer.ts`): pasted in the Terminal, it installs the latest version.
fn install_line(site_url: &str) -> String {
    format!("curl -fsSL {site_url}/install.sh | bash")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::email::french::assert_unbroken;

    #[test]
    fn they_are_in_good_french() {
        let email = invitation_email("a@example.fr", "https://trysouffle.com");
        assert_unbroken(&email.subject);
        assert_unbroken(&email.text);
        assert_unbroken(&email.html);
    }

    #[test]
    fn they_say_what_to_do_and_when() {
        let invited = invitation_email("a@example.fr", "https://trysouffle.com");
        assert!(
            invited
                .text
                .contains("curl -fsSL https://trysouffle.com/install.sh | bash")
        );
    }
}
