//! « Rester à moitié prix »: the next two months 4,50 € cheaper, for who pays by the month and is about to leave. Once per
//! customer, ever: Stripe keeps the trace on the subscription, `sync` copies it, and the copy never goes back to empty.

use uuid::Uuid;

use super::BillingState;
use super::customer;
use super::error::BillingError;
use super::paid::State;
use super::sync;

pub async fn stay(state: &BillingState, account_id: Uuid, stripe_id: &str) -> Result<(), BillingError> {
    let has = sync::customer(state, stripe_id).await?.unwrap_or_default();
    let is_active = has.subscription.is_some_and(|running| running.state == State::Active);
    let Some(subscription) = has.kept.filter(|_| is_active) else {
        return Err(BillingError::OfferUnavailable);
    };
    // La réponse d'avant s'est perdue : c'est déjà fait, et cela court encore.
    if subscription.took_half_price() && subscription.is_discounted() {
        return Ok(());
    }
    if !customer::can_take_offer(&state.pool, account_id).await? {
        return Err(BillingError::OfferUnavailable);
    }
    state.stripe.halve(&subscription).await?;
    sync::customer(state, stripe_id).await?;
    Ok(())
}
