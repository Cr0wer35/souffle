//! Reads at Stripe what a customer has, and writes it here. The only writer of a paid access: late, doubled or out of
//! order, the events all end up here and the result is what Stripe says now.

use std::time::Duration;

use time::OffsetDateTime;

use super::BillingState;
use super::customer::{self, Written};
use super::departure;
use super::error::BillingError;
use super::paid::{Paid, Running};
use super::refund;
use super::stripe::{Money, Subscription};
use super::withdrawal::{self, Purchase};
use crate::alert::Alert;

/// What a customer has after a reading.
#[derive(Debug, Default)]
pub struct Has {
    pub subscription: Option<Running>,
    pub lifetime: bool,
    /// What can be given back, or could lately: closed or not at the time of the reading, each caller judges at its own.
    pub purchases: Vec<Purchase>,
    /// The subscription above, as Stripe has it.
    pub kept: Option<Subscription>,
}

/// `None` for a customer that is not ours. What was paid for nothing is stopped and given back here: a lifetime payment
/// past the last place or a second one, a second subscription, one without an account. A failure on the way is tried
/// again with the next event, or the next night.
pub async fn customer(state: &BillingState, stripe_id: &str) -> Result<Option<Has>, BillingError> {
    loop {
        let Some(reading) = customer::reading_starts(&state.pool, stripe_id).await? else {
            return Ok(None);
        };
        let (subscriptions, mut pages) = tokio::try_join!(
            state.stripe.subscriptions_and_money(stripe_id),
            state.stripe.completed_pages(stripe_id)
        )?;
        // Renoncé : ce qui est rendu, ou en chemin, ne donne plus rien, quoi que devienne le remboursement.
        let withdrawn = departure::withdrawn(&state.pool, stripe_id).await?;
        pages.retain(|page| page.payment().is_none_or(|paid| !withdrawn.contains(&paid.id)));
        let paid = Paid::of(&subscriptions, &pages);
        let place = match customer::write(&state.pool, stripe_id, &paid, reading.started_at).await? {
            Written::Place => true,
            Written::NoPlace => false,
            // Une lecture plus récente a écrit, mais a pu échouer ensuite : on relit plutôt que de compter sur elle.
            Written::TooLate => continue,
        };
        stop_extra(state, &paid, &subscriptions, place, reading.has_account).await?;
        for bought in paid.for_life.iter().skip(usize::from(place)) {
            refund::paid_for_nothing(state, &bought.payment).await?;
        }
        let purchases = match reading.has_account {
            true => withdrawal::still_open(state, stripe_id, &subscriptions, &pages, reading.started_at).await?,
            false => Vec::new(),
        };
        customer::write_withdrawable(&state.pool, stripe_id, &purchases, reading.started_at).await?;
        let is_kept = |subscription: &Subscription| Some(&subscription.id) == paid.kept.as_ref() && !place;
        return Ok(Some(Has {
            subscription: paid.subscription,
            lifetime: place,
            purchases,
            kept: subscriptions.into_iter().find(is_kept),
        }));
    }
}

/// Leaves one subscription at most: none without an account, none that was given back by hand, which would take money
/// again next month. Beside a lifetime place, the one paid runs to the end of its period and is never renewed (Mathis,
/// 2026-12-15); one paid after the place began, for nothing, goes back and ends now.
async fn stop_extra(
    state: &BillingState,
    paid: &Paid,
    subscriptions: &[Subscription],
    place: bool,
    has_account: bool,
) -> Result<(), BillingError> {
    let kept = paid.kept.as_deref().filter(|_| has_account && !place);
    let one_is_enough = !has_account || place || kept.is_some();
    let extra = |subscription: &&Subscription| {
        !subscription.is_over()
            && Some(subscription.id.as_str()) != kept
            && (one_is_enough || subscription.money == Money::GivenBack)
    };
    let life_begins = paid
        .for_life
        .first()
        .filter(|_| place && has_account)
        .map(|bought| bought.at);
    for subscription in subscriptions.iter().filter(extra) {
        let payment = paid_for_nothing(subscription, life_begins);
        let runs_out = life_begins.is_some() && subscription.is_paid() && subscription.money == Money::Kept;
        if runs_out && payment.is_none() {
            if subscription.cancel_at.is_none() {
                state.stripe.stop_at_period_end(subscription).await?;
                tracing::info!("a subscription stops at the end of its period: the lifetime offer was bought");
            }
            continue;
        }
        // Rendu d'abord : une fois arrêté, plus rien ne dirait qu'il reste à rendre.
        if let Some(payment) = payment {
            refund::paid_for_nothing(state, payment).await?;
        }
        state.stripe.cancel(&subscription.id).await?;
        tracing::warn!(
            "a subscription was stopped: a second one, beside the lifetime offer, given back, or without an account"
        );
    }
    Ok(())
}

/// The payment to give back when a subscription is stopped. None for who stopped it before: its days were used. None
/// either for who moved to the lifetime offer, as the app said before they paid, unless the payment came after.
fn paid_for_nothing(subscription: &Subscription, life_begins: Option<OffsetDateTime>) -> Option<&str> {
    if subscription.money != Money::Kept || subscription.cancel_at.is_some() {
        return None;
    }
    let came_after = |begins: OffsetDateTime| subscription.last_invoiced_at() > Some(begins.unix_timestamp());
    subscription
        .last_payment()
        .filter(|_| life_begins.is_none_or(came_after))
}

/// Every customer once more: events may be lost, and an access that ends by mistake is seen by who pays.
pub async fn everybody(state: &BillingState) {
    if !state.stripe.is_open() {
        return;
    }
    let customers = match customer::all(&state.pool).await {
        Ok(customers) => customers,
        Err(error) => return tracing::error!(%error, "customers not read again"),
    };
    let mut failed = 0;
    for stripe_id in &customers {
        if let Err(error) = customer(state, stripe_id).await {
            tracing::error!(customer = stripe_id, %error, "customer not read again");
            failed += 1;
        }
        // Loin de ce que Stripe accepte par seconde, pour ne pas gêner qui paie à ce moment.
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    if failed > 0 {
        state.alerts.raise(Alert::PaymentsNotRead);
    }
    tracing::info!(customers = customers.len(), failed, "customers read again at Stripe");
}
