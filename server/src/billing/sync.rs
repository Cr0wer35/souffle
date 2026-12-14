//! Reads at Stripe what a customer has, and writes it here. The only writer of a paid access: late, doubled or out of
//! order, the events all end up here and the result is what Stripe says now.

use std::time::Duration;

use super::BillingState;
use super::customer::{self, Written};
use super::error::{BillingError, StripeFailure};
use super::paid::{Paid, Running};
use super::stripe::Subscription;

/// What a customer has after a reading.
#[derive(Debug, Default)]
pub struct Has {
    pub subscription: Option<Running>,
    pub lifetime: bool,
}

/// `None` for a customer that is not ours. What was paid for nothing is stopped and given back here: a lifetime payment
/// past the last place or a second one, a second subscription, one without an account. A failure on the way is tried
/// again with the next event, or the next night.
pub async fn customer(state: &BillingState, stripe_id: &str) -> Result<Option<Has>, BillingError> {
    loop {
        let Some(reading) = customer::reading_starts(&state.pool, stripe_id).await? else {
            return Ok(None);
        };
        let (subscriptions, pages) = tokio::try_join!(
            state.stripe.subscriptions(stripe_id),
            state.stripe.completed_pages(stripe_id)
        )?;
        let paid = Paid::of(&subscriptions, &pages);
        let place = match customer::write(&state.pool, stripe_id, &paid, reading.started_at).await? {
            Written::Place => true,
            Written::NoPlace => false,
            // Une lecture plus récente a écrit, mais a pu échouer ensuite : on relit plutôt que de compter sur elle.
            Written::TooLate => continue,
        };
        stop_extra(state, &paid, &subscriptions, place, reading.has_account).await?;
        for bought in paid.for_life.iter().skip(usize::from(place)) {
            give_back(state, &bought.payment).await?;
        }
        return Ok(Some(Has {
            subscription: paid.subscription,
            lifetime: place,
        }));
    }
}

/// Leaves one subscription at most: none beside a lifetime place, none without an account. The money goes back, except to
/// who moved from a subscription to the lifetime offer: the app said so before they paid.
async fn stop_extra(
    state: &BillingState,
    paid: &Paid,
    subscriptions: &[Subscription],
    place: bool,
    has_account: bool,
) -> Result<(), BillingError> {
    let kept = paid.kept.as_deref().filter(|_| has_account && !place);
    if has_account && !place && kept.is_none() {
        return Ok(());
    }
    let extra = |subscription: &&Subscription| !subscription.is_over() && Some(subscription.id.as_str()) != kept;
    for subscription in subscriptions.iter().filter(extra) {
        // Rendu d'abord : une fois arrêté, plus rien ne dirait qu'il reste à rendre.
        if let Some(payment) = subscription.last_payment().filter(|_| !has_account || !place) {
            give_back(state, payment).await?;
        }
        state.stripe.cancel(&subscription.id).await?;
        tracing::warn!("a subscription was stopped: a second one, beside the lifetime offer, or without an account");
    }
    Ok(())
}

/// A refund that Stripe refuses for good must not hold the rest: it is left to us, in the dashboard.
async fn give_back(state: &BillingState, payment: &str) -> Result<(), BillingError> {
    match state.stripe.refund(payment).await {
        Ok(()) => tracing::warn!(payment, "a payment was given back: it was for nothing"),
        Err(StripeFailure::Refused(status)) if StripeFailure::is_final(status) => {
            tracing::error!(payment, %status, "Stripe refuses to give a payment back: look at it in the dashboard");
        }
        Err(failure) => return Err(failure.into()),
    }
    Ok(())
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
    tracing::info!(customers = customers.len(), failed, "customers read again at Stripe");
}
