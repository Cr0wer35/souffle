//! Stopping at the end of what is paid, and taking it back until then. At Stripe first, then read again (`sync`). A stop
//! is written before Stripe is asked: when its answer is lost, the night sees whether Stripe did it, and acknowledges it.

use time::OffsetDateTime;
use uuid::Uuid;

use super::BillingState;
use super::departure::{self, Stopping};
use super::error::{BillingError, StripeFailure};
use super::offer::{HalfPrice, Offer};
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
    let running: Vec<&Subscription> = subscriptions.iter().filter(|s| !s.is_over()).collect();
    let Some(offer) = running.iter().find_map(|subscription| subscription.offer()) else {
        // Arrêté aussitôt tout à l'heure : la même réponse.
        return match departure::just_stopped(&state.pool, stripe_id).await? {
            true => Ok(()),
            false => Err(BillingError::NoSubscription),
        };
    };
    let to_stop: Vec<&Subscription> = running
        .iter()
        .copied()
        .filter(|subscription| !subscription.is_paid() || subscription.cancel_at.is_none())
        .collect();
    if to_stop.is_empty() {
        return already_ending(state, stripe_id, asked_at).await;
    }
    if to_stop.iter().any(|subscription| subscription.cancel_at.is_none()) {
        // Stripe le renouvelle : un arrêt d'avant ne dit plus vrai (une reprise dont la réponse s'est perdue).
        departure::undo_stops(&state.pool, stripe_id).await?;
    }
    let stopping = Stopping {
        stripe_id,
        offer,
        cents: price(offer, to_stop.iter().any(|subscription| subscription.is_discounted())),
        subscriptions: to_stop.iter().map(|subscription| subscription.id.clone()).collect(),
        asked_at,
        ends_at: to_stop.iter().map(|s| ends_at(s, asked_at)).max().unwrap_or(asked_at),
    };
    let begun = departure::begin_stop(&state.pool, &stopping).await?;
    // Compté à la demande, jamais gardé à côté : un arrêt que Stripe refuse ensuite compte aussi.
    if begun.is_new {
        reason::count(&state.pool, Departure::Stop, reason::code(reason)).await;
    }
    for subscription in &to_stop {
        match subscription.is_paid() {
            true => state.stripe.stop_at_period_end(subscription).await?,
            false => state.stripe.cancel(&subscription.id).await?,
        }
    }
    let has = sync::customer(state, stripe_id).await?.unwrap_or_default();
    let ended_now = to_stop.iter().filter(|subscription| !subscription.is_paid());
    void_unpaid(state, begun.id, ended_now.map(|subscription| subscription.id.as_str())).await?;
    let ends_at = has
        .subscription
        .filter(|_| has.kept.is_some())
        .map(|running| running.ends_at);
    Ok(departure::confirm_stop(&state.pool, begun.id, ends_at.unwrap_or(asked_at)).await?)
}

/// Ended at once after a refused card: what it billed and nobody paid is voided, so that the acknowledgement's « vous ne
/// devez rien » is true and Stripe stops asking (Mathis, 2026-12-16). Until then the stop is not confirmed, nor written
/// about: an answer lost is read again (the invoice is no longer open), a refusal is told to us.
async fn void_unpaid<'a>(
    state: &BillingState,
    stop: Uuid,
    subscriptions: impl Iterator<Item = &'a str>,
) -> Result<(), BillingError> {
    for subscription in subscriptions {
        for invoice in state.stripe.unpaid_invoices(subscription).await? {
            if let Err(failure) = state.stripe.void(&invoice).await {
                if let StripeFailure::Refused(status) = failure
                    && StripeFailure::is_final(status)
                {
                    state.alerts.invoice_left_open(&stop.to_string());
                }
                return Err(failure.into());
            }
        }
    }
    Ok(())
}

/// What it costs now: during the two months at half price, the price they pay.
fn price(offer: Offer, is_discounted: bool) -> i64 {
    match is_discounted {
        true => offer.cents() - HalfPrice::CENTS_OFF,
        false => offer.cents(),
    }
}

/// The end of what is paid; at once for what was not paid.
fn ends_at(subscription: &Subscription, asked_at: OffsetDateTime) -> OffsetDateTime {
    let period_end = subscription.item().map(|item| item.current_period_end);
    period_end
        .filter(|_| subscription.is_paid())
        .and_then(|end| OffsetDateTime::from_unix_timestamp(end).ok())
        .unwrap_or(asked_at)
}

/// Stopped already, by the portal or a request whose answer was lost: acknowledged if it was not, nothing counted.
async fn already_ending(state: &BillingState, stripe_id: &str, asked_at: OffsetDateTime) -> Result<(), BillingError> {
    let has = sync::customer(state, stripe_id).await?.unwrap_or_default();
    let Some(running) = has.subscription.filter(|_| has.kept.is_some()) else {
        return Ok(());
    };
    let stopping = Stopping {
        stripe_id,
        offer: running.offer,
        cents: price(
            running.offer,
            has.kept.as_ref().is_some_and(Subscription::is_discounted),
        ),
        subscriptions: Vec::new(),
        asked_at,
        ends_at: running.ends_at,
    };
    departure::add_stop(&state.pool, &stopping).await?;
    Ok(())
}

/// Every night: a stop whose answer was lost is confirmed when Stripe did it, forgotten when it did not (the person read
/// that it was not done).
pub async fn confirm_all(state: &BillingState) {
    let pending = match departure::pending_stops(&state.pool).await {
        Ok(pending) => pending,
        Err(error) => return tracing::error!(%error, "stops under way not read"),
    };
    for stop in pending {
        let _turn = state.turns.of(stop.account_id.unwrap_or_default()).await;
        if let Err(error) = confirm_one(state, &stop).await {
            tracing::error!(customer = stop.stripe_id, %error, "a stop asked is still not confirmed");
        }
    }
}

async fn confirm_one(state: &BillingState, stop: &departure::Pending) -> Result<(), BillingError> {
    // Relu une fois son tour venu : la personne a pu redemander, ou reprendre, entre-temps.
    let Some(asked) = departure::pending_stop(&state.pool, stop.id).await? else {
        return Ok(());
    };
    let subscriptions = state.stripe.subscriptions(&stop.stripe_id).await?;
    let is_stopped = |id: &String| {
        let found = subscriptions.iter().find(|subscription| &subscription.id == id);
        found.is_some_and(|subscription| subscription.is_over() || subscription.cancel_at.is_some())
    };
    if !asked.subscriptions.iter().all(is_stopped) {
        return Ok(departure::drop_stop(&state.pool, stop.id).await?);
    }
    let ended = subscriptions
        .iter()
        .filter(|s| s.is_over() && asked.subscriptions.contains(&s.id));
    if let Err(error) = void_unpaid(state, stop.id, ended.map(|subscription| subscription.id.as_str())).await {
        state.alerts.invoice_left_open(&stop.id.to_string());
        return Err(error);
    }
    let has = sync::customer(state, &stop.stripe_id).await?.unwrap_or_default();
    let ends_at = has
        .subscription
        .filter(|_| has.kept.is_some())
        .map(|running| running.ends_at);
    let ends_at = ends_at.or(asked.ends_at).unwrap_or(stop.asked_at);
    Ok(departure::confirm_stop(&state.pool, stop.id, ends_at).await?)
}

/// Only the one that gives access: taking another one back would have two of them renew.
pub async fn resume(state: &BillingState, stripe_id: &str) -> Result<(), BillingError> {
    let has = sync::customer(state, stripe_id).await?.unwrap_or_default();
    let (Some(running), Some(subscription)) = (has.subscription, has.kept) else {
        return Err(BillingError::NoSubscription);
    };
    match running.state {
        // Repris déjà, peut-être par une demande dont la réponse s'est perdue : l'arrêt d'avant ne dit plus vrai.
        State::Active => return Ok(departure::undo_stops(&state.pool, stripe_id).await?),
        State::CardRefused => return Err(BillingError::CardRefused),
        State::Ending => state.stripe.go_on(&subscription).await?,
    }
    departure::undo_stops(&state.pool, stripe_id).await?;
    sync::customer(state, stripe_id).await?;
    Ok(())
}
