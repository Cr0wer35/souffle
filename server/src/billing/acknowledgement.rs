//! Tells somebody in writing what became of their stop or their withdrawal, as the law wants: a stop done, a withdrawal
//! received and under way, then a withdrawal whose money left. Sent after the answer, from the `departures` table: an
//! e-mail that does not leave undoes nothing, and is tried again every night until it does. Taken before it is sent, and
//! taken back from a task that stopped half-way.

use uuid::Uuid;

use super::BillingState;
use super::departure::{self, Letter};
use super::offer::Offer;
use super::owed;
use super::reason::Departure;
use super::refund;
use crate::alert::Alert;
use crate::email::Email;
use crate::email::billing::{End, GivenBack, stop_email, withdrawal_email, withdrawal_received_email};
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

/// Taken before it leaves: two tasks never write the same one. A withdrawal settled at once gets its « reçue », then its
/// « parti »; and a « parti » again when its money came back and was settled again while the first was leaving.
async fn send(state: &BillingState, id: Uuid) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    for _ in 0..3 {
        let Some(letter) = departure::claim(&state.pool, id).await? else {
            return Ok(());
        };
        // Compté parmi ceux du jour, jamais refusé : la loi le veut.
        let _ = state.limits.mail();
        let email = email(state, id, &letter).await?;
        if let Err(failure) = state.mailer.send(&email).await {
            departure::still_owed(&state.pool, id).await?;
            // Pas seulement dans les journaux : la loi veut cet écrit, et personne ne les lit chaque jour.
            state.alerts.raise(Alert::LawMailNotSent);
            return Err(failure.into());
        }
        departure::sent(&state.pool, id, letter.is_receipt).await?;
    }
    Ok(())
}

async fn email(state: &BillingState, id: Uuid, owed: &Letter) -> Result<Email, sqlx::Error> {
    let mut offers: Vec<Offer> = owed.offers.iter().filter_map(|code| Offer::from_code(code)).collect();
    offers.dedup();
    if owed.action == Departure::Stop.as_str() {
        let what: Vec<String> = offers
            .iter()
            .map(|offer| format!("{} ({})", offer.in_french(), euros(owed.cents)))
            .collect();
        let ends_at = owed.ends_at.filter(|ends_at| *ends_at > owed.asked_at);
        return Ok(stop_email(&owed.email, &what.join(" et "), owed.asked_at, ends_at));
    }
    if owed.is_receipt {
        let owed_by = (owed.asked_at + refund::OWED_WITHIN).date();
        return Ok(withdrawal_received_email(&owed.email, owed.asked_at, owed_by));
    }
    // Ce qui est parti, pas ce qui était dû à la demande : une part a pu être rendue entre-temps, ou reprise par la banque.
    let settled = owed::settled(&state.pool, id).await?;
    let ended: Vec<String> = settled
        .offers
        .iter()
        .map(|offer| format!("à votre {}", offer.in_french()))
        .collect();
    let given = GivenBack {
        by_card: settled.by_card,
        by_hand: settled.by_hand,
        bank_took_some: settled.taken_back,
    };
    let end = match owed.is_ended {
        true => End::Made,
        false => End::UnderWay,
    };
    Ok(withdrawal_email(
        &owed.email,
        &ended.join(" et "),
        owed.asked_at,
        &given,
        end,
    ))
}
