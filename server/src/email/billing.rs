//! What the law wants in writing: a stop and a withdrawal are acknowledged with their date and time, a yearly renewal is
//! announced. And the link to do the first two without the app. Every time is Paris's.

use time::{Date, PrimitiveDateTime};

use super::Email;
use super::french::{day, euros, moment};
use super::letter::{Line, letter};

const THANKS: &str = "Merci d’avoir dicté avec Souffle.";

/// `what`: « abonnement mensuel (8,99 €) ». `ends_at`: none when nothing was paid ahead, it ended as it was asked.
pub fn stop_email(to: &str, what: &str, asked_at: PrimitiveDateTime, ends_at: Option<PrimitiveDateTime>) -> Email {
    let received = format!("Nous avons bien reçu votre résiliation le {}.", moment(asked_at));
    let lines = match ends_at {
        Some(ends_at) => vec![
            Line::Text(received),
            Line::Framed(format!(
                "Votre {what} s’arrête le {}\u{a0}: aucun paiement ne sera plus prélevé.",
                moment(ends_at)
            )),
            Line::Text(
                "Jusque-là, vous parlez sans compter\u{a0}; ensuite, Souffle passe en formule gratuite.".to_owned(),
            ),
            Line::Text(format!(
                "Vous changez d’avis\u{a0}? Réglages › Compte › Reprendre mon abonnement, jusqu’au {}.",
                day(ends_at.date())
            )),
            Line::Text(THANKS.to_owned()),
        ],
        None => vec![
            Line::Text(received),
            Line::Framed(format!(
                "Votre {what} s’est arrêté aussitôt\u{a0}: aucun paiement ne sera plus prélevé."
            )),
            Line::Text(
                "Le dernier paiement n’était pas passé\u{a0}: vous ne devez rien, et Souffle passe en formule gratuite."
                    .to_owned(),
            ),
            Line::Text(THANKS.to_owned()),
        ],
    };
    letter(to, "Votre résiliation est enregistrée", &lines)
}

/// What a withdrawal gave back, in cents.
pub struct GivenBack {
    /// By Stripe, to the means of payment of the purchase.
    pub by_card: i64,
    /// Another way, agreed with the person (a bank transfer, the card being closed).
    pub by_hand: i64,
    /// A payment the bank took back after a dispute, which we do not give back a second time.
    pub bank_took_some: bool,
}

/// Whether Stripe stopped what a withdrawal ends.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum End {
    /// Nothing will be taken any more.
    Made,
    /// Stripe has not stopped it yet: we keep asking, and what it would take meanwhile goes back.
    UnderWay,
}

/// Once every payment is settled. `to_what`: « à votre abonnement mensuel et à votre accès à vie ».
pub fn withdrawal_email(to: &str, to_what: &str, asked_at: PrimitiveDateTime, given: &GivenBack, end: End) -> Email {
    let ends = match end {
        End::Made => format!("Elle met fin {to_what}\u{a0}: aucun paiement ne sera plus prélevé."),
        End::UnderWay => format!(
            "Elle met fin {to_what}. L’arrêt des prélèvements est en cours\u{a0}: si un paiement était encore prélevé d’ici \
             là, il vous serait remboursé en entier."
        ),
    };
    let mut lines = vec![Line::Text(format!(
        "Nous avons bien reçu votre rétractation le {}. {ends}",
        moment(asked_at)
    ))];
    lines.extend(how_it_went_back(given));
    if given.bank_took_some {
        lines.push(Line::Text(
            "Le paiement contesté auprès de votre banque a été repris par elle\u{a0}: nous ne le remboursons pas une seconde fois."
                .to_owned(),
        ));
    }
    lines.push(Line::Text("Vos dictées restent sur votre Mac.".to_owned()));
    lines.push(Line::Text(THANKS.to_owned()));
    letter(to, "Votre rétractation est enregistrée", &lines)
}

fn how_it_went_back(given: &GivenBack) -> Vec<Line> {
    let card_left =
        Line::Text("Le remboursement est parti. Selon votre banque, il arrive sous 5 à 10 jours ouvrés.".to_owned());
    // « En entier » ne se dit pas de ce que nous rendons quand la banque en a rendu une part elle-même.
    let (whole, whole_of_both) = match given.bank_took_some {
        true => ("", ""),
        false => (", en entier,", ", en entier"),
    };
    match (given.by_card, given.by_hand) {
        (0, 0) => Vec::new(),
        (card, 0) => vec![
            Line::Framed(format!(
                "{} vous sont remboursés{whole} par le moyen de paiement de votre achat.",
                euros(card)
            )),
            card_left,
        ],
        (0, hand) => vec![Line::Framed(format!(
            "{} vous sont remboursés{whole} par un autre moyen que celui de votre achat, comme convenu avec vous.",
            euros(hand)
        ))],
        (card, hand) => vec![
            Line::Framed(format!(
                "{} vous sont remboursés{whole_of_both}\u{a0}: {} par le moyen de paiement de votre achat, {} par un autre \
                 moyen, comme convenu avec vous.",
                euros(card + hand),
                euros(card),
                euros(hand)
            )),
            card_left,
        ],
    }
}

/// A withdrawal written and not finished: Stripe did not answer, or the money waits on our balance. `owed_by`: the last
/// day the law gives us.
pub fn withdrawal_received_email(to: &str, asked_at: PrimitiveDateTime, owed_by: Date) -> Email {
    let lines = [
        Line::Text(format!(
            "Nous avons bien reçu votre rétractation le {}.",
            moment(asked_at)
        )),
        Line::Framed(format!(
            "Elle est en cours\u{a0}: nous la terminons nous-mêmes, sans que vous ayez à la refaire. Votre contrat prend fin, \
             et ce que vous avez payé vous est remboursé en entier au plus tard le {}.",
            day(owed_by)
        )),
        Line::Text("Un second e-mail vous dira quand le remboursement sera parti.".to_owned()),
        Line::Text(THANKS.to_owned()),
    ];
    letter(to, "Votre rétractation est bien reçue", &lines)
}

/// Article L. 215-1 of the code de la consommation: the last day to refuse the renewal, in a frame of its own.
pub fn renewal_email(to: &str, cents: i64, renews_at: PrimitiveDateTime, site_url: &str) -> Email {
    let price = euros(cents);
    let lines = [
        Line::Text(format!(
            "Votre abonnement annuel à Souffle se renouvelle pour un an le {}, au prix de {price}.",
            day(renews_at.date())
        )),
        Line::Framed(format!(
            "Vous ne voulez pas le renouveler\u{a0}? Résiliez avant le {}.",
            moment(renews_at)
        )),
        Line::Text(format!(
            "Dans Souffle\u{a0}: Réglages › Compte › Résilier votre contrat. Sans l’app\u{a0}: {site_url}/resilier. C’est \
             gratuit, et ce que vous avez payé reste à vous jusqu’à cette date."
        )),
        Line::Text(format!(
            "Si vous ne faites rien, votre abonnement continue et {price} sont prélevés ce jour-là."
        )),
    ];
    letter(to, "Votre abonnement annuel se renouvelle bientôt", &lines)
}

/// `link` is built by the server (hex token).
pub fn leaving_link_email(to: &str, link: &str) -> Email {
    let lines = [
        Line::Text(
            "Vous avez demandé à résilier votre contrat Souffle, ou à y renoncer. Cette page vous montre ce qui change et vous \
             laisse confirmer\u{a0}:"
                .to_owned(),
        ),
        Line::Button {
            label: "Résilier ou renoncer",
            url: link.to_owned(),
        },
        Line::Text("Le lien est valable une heure et ne sert qu’une seule fois. Rien ne change sans votre confirmation.".to_owned()),
        Line::Text("Vous n’avez rien demandé\u{a0}? Ignorez cet e-mail.".to_owned()),
    ];
    letter(to, "Votre lien pour résilier ou renoncer", &lines)
}

#[cfg(test)]
mod tests {
    use time::macros::datetime;

    use super::super::french::assert_unbroken;
    use super::*;

    fn given(by_card: i64, by_hand: i64, bank_took_some: bool) -> GivenBack {
        GivenBack {
            by_card,
            by_hand,
            bank_took_some,
        }
    }

    #[test]
    fn they_are_in_good_french() {
        let at = datetime!(2026-12-15 18:42);
        for email in [
            stop_email("a@example.fr", "abonnement mensuel (8,99\u{a0}€)", at, Some(at)),
            stop_email("a@example.fr", "abonnement mensuel (8,99\u{a0}€)", at, None),
            withdrawal_email(
                "a@example.fr",
                "à votre accès à vie",
                at,
                &given(19_900, 0, false),
                End::Made,
            ),
            withdrawal_email(
                "a@example.fr",
                "à votre abonnement mensuel",
                at,
                &given(0, 0, true),
                End::Made,
            ),
            withdrawal_email(
                "a@example.fr",
                "à votre accès à vie",
                at,
                &given(0, 19_900, false),
                End::Made,
            ),
            withdrawal_email(
                "a@example.fr",
                "à votre accès à vie",
                at,
                &given(300, 599, false),
                End::Made,
            ),
            withdrawal_email(
                "a@example.fr",
                "à votre abonnement mensuel",
                at,
                &given(899, 0, false),
                End::UnderWay,
            ),
            withdrawal_email(
                "a@example.fr",
                "à votre abonnement mensuel",
                at,
                &given(599, 0, true),
                End::Made,
            ),
            withdrawal_received_email("a@example.fr", at, at.date()),
            renewal_email("a@example.fr", 8_499, at, "https://site.test"),
            leaving_link_email("a@example.fr", "https://api.test/v1/leaving/open?token=ab"),
        ] {
            for text in [&email.subject, &email.text, &email.html] {
                assert_unbroken(text);
                assert!(!text.contains("{{"), "{text}");
            }
        }
    }
}
