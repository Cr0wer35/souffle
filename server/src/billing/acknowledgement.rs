//! Tells somebody in writing that their stop or their withdrawal is done, as the law wants. Sent after the answer, from the
//! `departures` table: an e-mail that does not leave undoes nothing, and is tried again every night until it does.

use uuid::Uuid;

use super::BillingState;
use super::departure::{self, Owed};
use super::offer::Offer;
use super::reason::Departure;
use crate::email::Email;
use crate::email::billing::{stop_email, withdrawal_email};
use crate::email::french::euros;

/// To one customer, or to everybody (`None`).
pub async fn send_owed(state: &BillingState, stripe_id: Option<&str>) {
    let owed = match departure::owed(&state.pool, stripe_id).await {
        Ok(owed) => owed,
        Err(error) => return tracing::error!(%error, "acknowledgements not read"),
    };
    for id in owed {
        if let Err(error) = send(state, id).await {
            tracing::error!(departure = %id, %error, "an acknowledgement was not sent: tried again tonight");
        }
    }
}

/// Claimed before it leaves: two tasks never write the same one.
async fn send(state: &BillingState, id: Uuid) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let Some(owed) = departure::claim(&state.pool, id).await? else {
        return Ok(());
    };
    // Compté parmi ceux du jour, jamais refusé : la loi le veut.
    let _ = state.limits.mail();
    let Err(failure) = state.mailer.send(&email(&owed)).await else {
        return Ok(());
    };
    departure::still_owed(&state.pool, id).await?;
    Err(failure.into())
}

fn email(owed: &Owed) -> Email {
    let mut offers: Vec<Offer> = owed.offers.iter().filter_map(|code| Offer::from_code(code)).collect();
    offers.dedup();
    if owed.action == Departure::Withdraw.as_str() {
        let ended: Vec<String> = offers
            .iter()
            .map(|offer| format!("à votre {}", offer.in_french()))
            .collect();
        return withdrawal_email(&owed.email, &ended.join(" et "), owed.asked_at, owed.cents);
    }
    let what: Vec<String> = offers
        .iter()
        .map(|offer| format!("{} ({})", offer.in_french(), euros(offer.cents())))
        .collect();
    let ends_at = owed.ends_at.filter(|ends_at| *ends_at > owed.asked_at);
    stop_email(&owed.email, &what.join(" et "), owed.asked_at, ends_at)
}
