//! The page the link of the site opens: what the app shows before a stop and before a withdrawal, with the same words. Nothing
//! in it comes from people: the token is hexadecimal, the rest is ours.

use time::Date;

use super::BillingState;
use super::deadline;
use super::offer::{HalfPrice, Offer};
use super::shown::Billing;
use crate::email::french::{count, day, euros};
use crate::usage::access::FREE;
use crate::usage::free_week;

const REASONS: [(&str, &str); 5] = [
    ("too_expensive", "Trop cher"),
    ("little_use", "Je dicte peu"),
    ("missing_feature", "Il manque quelque chose"),
    ("works_badly", "Ça ne marche pas bien"),
    ("other", "Autre"),
];

pub async fn html(state: &BillingState, billing: &Billing, token: &str) -> Result<String, sqlx::Error> {
    let mut sections = String::new();
    let mut can_stop = false;
    if let Some(subscription) = &billing.subscription {
        can_stop = subscription.can_stop();
        sections = match subscription.state.as_str() {
            "ending" => already_stopped(deadline::day_in_paris(&state.pool, subscription.ends_at).await?),
            "card_refused" => refused_card(state, token),
            _ => {
                let ends_on = deadline::day_in_paris(&state.pool, subscription.ends_at).await?;
                stop(state, ends_on, billing.can_take_offer, token)
            }
        };
    }
    if let Some(withdrawal) = billing.pending_withdrawal() {
        sections += &under_way(
            withdrawal.cents,
            deadline::day_in_paris(&state.pool, withdrawal.owed_by).await?,
        );
    }
    if let (Some(until), Some(cents)) = (billing.withdraw_until, billing.refund_cents) {
        let renounce = renounce(state, cents, deadline::day_in_paris(&state.pool, until).await?, token);
        sections += &match can_stop {
            true => format!(
                "<details><summary>Acheté il y a moins de 14\u{a0}jours\u{a0}? Renoncer au contrat ici</summary>\n{renounce}</details>\n"
            ),
            false => renounce,
        };
    }
    Ok(include_str!("templates/leaving.html").replace("{{sections}}", &sections))
}

fn stop(state: &BillingState, ends_on: Date, can_take_offer: bool, token: &str) -> String {
    let offer = if can_take_offer {
        half_price(token)
    } else {
        String::new()
    };
    format!(
        "<h1>Résilier votre contrat</h1>\n<p>Souffle reste à vous jusqu’au {}. Ensuite\u{a0}:</p>\n{}{offer}{}",
        day(ends_on),
        free_part(),
        confirm(
            state,
            "stop",
            "Confirmer la résiliation",
            "Garder mon abonnement",
            token
        )
    )
}

/// Asked already: nothing to do but wait, and it is said until when.
fn under_way(cents: i64, owed_by: Date) -> String {
    format!(
        "<h1>Rétractation en cours</h1>\n<p>Votre rétractation est reçue\u{a0}: vous n’avez rien à refaire. {} vous sont remboursés \
         en entier au plus tard le {}, et un e-mail vous le dira.</p>\n",
        euros(cents),
        day(owed_by)
    )
}

fn refused_card(state: &BillingState, token: &str) -> String {
    format!(
        "<h1>Résilier votre contrat</h1>\n<p>Votre dernier paiement n’est pas passé\u{a0}: votre abonnement s’arrête aussitôt, \
         et vous ne devez rien. Ensuite\u{a0}:</p>\n{}{}",
        free_part(),
        confirm(
            state,
            "stop",
            "Confirmer la résiliation",
            "Garder mon abonnement",
            token
        )
    )
}

fn already_stopped(ends_on: Date) -> String {
    format!(
        "<p>Votre contrat est déjà résilié\u{a0}: Souffle reste à vous jusqu’au {}.</p>\n",
        day(ends_on)
    )
}

fn free_part() -> String {
    format!(
        "<ul><li>environ {}\u{a0}mots par semaine, au lieu de sans compter\u{a0};</li><li>{}\u{a0}minutes de réunion par \
         semaine\u{a0};</li><li>vos dictées et votre Plume restent sur votre Mac.</li></ul>\n",
        count(free_week::words(FREE.dictation_seconds)),
        FREE.meeting_seconds / 60
    )
}

fn half_price(token: &str) -> String {
    let month = Offer::Month.cents();
    format!(
        "<form class=\"offer\" method=\"post\" action=\"/v1/leaving/stay\">\n<small>Avant de partir</small>\n<b>Les deux \
         prochains mois à {}</b>\n<small>Moitié prix, puis {} comme avant.</small>\n{}<button type=\"submit\">Rester à moitié \
         prix</button>\n</form>\n",
        euros(month - HalfPrice::CENTS_OFF),
        euros(month),
        hidden(token)
    )
}

fn renounce(state: &BillingState, cents: i64, last_day: Date, token: &str) -> String {
    format!(
        "<h1>Renoncer au contrat</h1>\n<p>Vous changez d’avis dans les 14\u{a0}jours\u{a0}: c’est votre droit, sans raison à \
         donner, jusqu’au {} inclus.</p>\n<ul><li>{} remboursés sur votre carte, sous 5 à 10\u{a0}jours ouvrés\u{a0};</li><li>Souffle passe \
         en formule gratuite aujourd’hui\u{a0};</li><li>un e-mail confirme votre demande.</li></ul>\n{}",
        day(last_day),
        euros(cents),
        confirm(state, "withdraw", "Confirmer la rétractation", "Garder Souffle", token)
    )
}

fn confirm(state: &BillingState, action: &str, button: &str, keep: &str, token: &str) -> String {
    let reasons: String = REASONS
        .iter()
        .map(|(code, label)| {
            format!("<label><input type=\"radio\" name=\"reason\" value=\"{code}\"> {label}</label>\n")
        })
        .collect();
    format!(
        "<form method=\"post\" action=\"/v1/leaving/{action}\">\n{}<fieldset><legend>Pourquoi\u{a0}? (facultatif)</legend>\n\
         {reasons}</fieldset>\n<div class=\"end\"><a class=\"keep\" href=\"{}\">{keep}</a><button type=\"submit\">{button}\
         </button></div>\n</form>\n",
        hidden(token),
        state.site_url
    )
}

fn hidden(token: &str) -> String {
    format!("<input type=\"hidden\" name=\"token\" value=\"{token}\">\n")
}
