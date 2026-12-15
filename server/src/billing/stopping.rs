//! Stopping at the end of what is paid, and taking it back until then. At Stripe first, then read again (`sync`).

use time::OffsetDateTime;

use super::BillingState;
use super::departure::{self, Stopped};
use super::error::BillingError;
use super::paid::State;
use super::reason::{self, Departure, Reason};
use super::stripe::Subscription;
use super::sync;

/// Nothing more is taken, whatever runs. One already ending is left as it is. One whose card was refused, or that was
/// never paid, ends at once: no paid day is left, and Stripe would go on trying the card until the end of the period.
pub async fn stop(
    state: &BillingState,
    stripe_id: &str,
    reason: Option<Reason>,
    asked_at: OffsetDateTime,
) -> Result<(), BillingError> {
    let subscriptions = state.stripe.subscriptions(stripe_id).await?;
    let Some(offer) = subscriptions.iter().find_map(Subscription::offer) else {
        return Err(BillingError::NoSubscription);
    };
    let mut is_new = false;
    let mut ended = None;
    for subscription in subscriptions.iter().filter(|subscription| !subscription.is_over()) {
        if !subscription.is_paid() {
            state.stripe.cancel(&subscription.id).await?;
            ended = subscription.offer();
        } else if subscription.cancel_at.is_none() {
            state.stripe.stop_at_period_end(subscription).await?;
        } else {
            continue;
        }
        is_new = true;
    }
    let has = sync::customer(state, stripe_id).await?.unwrap_or_default();
    if is_new {
        departure::undo_stops(&state.pool, stripe_id).await?;
        reason::count(&state.pool, Departure::Stop, reason).await;
    }
    let running = has.subscription.filter(|_| has.kept.is_some());
    let (offer, ends_at) = match running {
        Some(running) => (running.offer, running.ends_at),
        None if is_new => (ended.unwrap_or(offer), asked_at),
        // Déjà fini avant qu'on le demande : rien à annoncer.
        None => return Ok(()),
    };
    let stopped = Stopped {
        stripe_id,
        offer,
        asked_at,
        ends_at,
    };
    departure::add_stop(&state.pool, &stopped).await?;
    Ok(())
}

/// Only the one that gives access: taking another one back would have two of them renew.
pub async fn resume(state: &BillingState, stripe_id: &str) -> Result<(), BillingError> {
    let has = sync::customer(state, stripe_id).await?.unwrap_or_default();
    let (Some(running), Some(subscription)) = (has.subscription, has.kept) else {
        return Err(BillingError::NoSubscription);
    };
    match running.state {
        State::Active => return Ok(()),
        State::CardRefused => return Err(BillingError::CardRefused),
        State::Ending => state.stripe.go_on(&subscription).await?,
    }
    departure::undo_stops(&state.pool, stripe_id).await?;
    sync::customer(state, stripe_id).await?;
    Ok(())
}
