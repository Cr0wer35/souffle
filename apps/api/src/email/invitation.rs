//! An invitation: what goes at once to the address the friend gave, and the word a week before his three months end.

use time::Date;

use super::Email;
use super::french::day;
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

/// `ends_on`: the day in Paris.
pub fn end_email(to: &str, ends_on: Date, site_url: &str) -> Email {
    let lines = [
        Line::Text(format!("Vos trois mois offerts finissent le {}.", day(ends_on))),
        Line::Text(format!(
            "Ensuite Souffle reste gratuit, avec un peu moins de mots chaque semaine. Si vous voulez garder tout, \
             l’abonnement est sur {site_url}/tarifs."
        )),
        Line::Text("Merci d’avoir essayé Souffle.".to_owned()),
    ];
    letter(
        to,
        &format!("Vos trois mois de Souffle finissent le {}", day(ends_on)),
        &lines,
    )
}

/// The site's own (`apps/web/src/components/installer.ts`): pasted in the Terminal, it installs the latest version.
fn install_line(site_url: &str) -> String {
    format!("curl -fsSL {site_url}/install.sh | bash")
}

#[cfg(test)]
mod tests {
    use time::macros::date;

    use super::*;
    use crate::email::french::assert_unbroken;

    #[test]
    fn they_are_in_good_french() {
        for email in [
            invitation_email("a@example.fr", "https://trysouffle.com"),
            end_email("a@example.fr", date!(2027 - 03 - 01), "https://trysouffle.com"),
        ] {
            assert_unbroken(&email.subject);
            assert_unbroken(&email.text);
            assert_unbroken(&email.html);
        }
    }

    #[test]
    fn they_say_what_to_do_and_when() {
        let invited = invitation_email("a@example.fr", "https://trysouffle.com");
        assert!(
            invited
                .text
                .contains("curl -fsSL https://trysouffle.com/install.sh | bash")
        );
        let ending = end_email("a@example.fr", date!(2027 - 03 - 01), "https://trysouffle.com");
        assert_eq!(ending.subject, "Vos trois mois de Souffle finissent le 1er mars 2027");
        assert!(ending.text.contains("https://trysouffle.com/tarifs"));
    }
}
