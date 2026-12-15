//! Changing one's mind within the 14 days of a purchase (`deadline`): the whole amount goes back, the subscription ends at
//! once. A purchase is a subscription with all that was paid for it, or a payment for life; a renewal is not one.

use time::OffsetDateTime;

use super::BillingState;
use super::deadline;
use super::error::BillingError;
use super::offer::Offer;
use super::stripe::{CompletedPage, Money, Payment, Subscription};

/// Something bought whose days still run, with money to give back.
#[derive(Debug, Clone)]
pub struct Purchase {
    /// At Stripe: `sub_…`, or `pi_…` for life.
    pub id: String,
    pub offer: Offer,
    pub cents: i64,
    /// The first instant that is too late.
    pub closes_at: OffsetDateTime,
}

/// Read at Stripe for the recent ones only, whatever became of them: stopped or not, its money can go back.
pub async fn still_open(
    state: &BillingState,
    subscriptions: &[Subscription],
    pages: &[CompletedPage],
    now: OffsetDateTime,
) -> Result<Vec<Purchase>, BillingError> {
    let recent = |made_at: i64| made_at > (now - deadline::LONGEST).unix_timestamp();
    let mut purchases = Vec::new();
    for subscription in subscriptions.iter().filter(|s| recent(s.created)) {
        if let Some(offer) = subscription.offer() {
            let payments = state.stripe.payments_of(&subscription.id).await?;
            purchases.extend(purchase(state, &subscription.id, offer, &payments, now).await?);
        }
    }
    for page in pages.iter().filter(|page| recent(page.created) && page.is_lifetime()) {
        // Relu : la lecture qui précède a pu le rendre (une place de trop).
        if let Some(paid) = page.payment()
            && let Some(payment) = state.stripe.payment(&paid.id).await?
        {
            purchases.extend(purchase(state, &paid.id, Offer::Lifetime, &[payment], now).await?);
        }
    }
    Ok(purchases)
}

/// `None` when it is too late, when nothing is left to give back, or when the bank already took a part of it.
async fn purchase(
    state: &BillingState,
    id: &str,
    offer: Offer,
    payments: &[Payment],
    now: OffsetDateTime,
) -> Result<Option<Purchase>, BillingError> {
    let first = payments.iter().map(|payment| payment.paid_at).min();
    let Some(bought_at) = first.and_then(|paid_at| OffsetDateTime::from_unix_timestamp(paid_at).ok()) else {
        return Ok(None);
    };
    let cents = payments.iter().map(|payment| payment.left).sum();
    if cents == 0 || payments.iter().any(|payment| payment.money == Money::TakenBack) {
        return Ok(None);
    }
    let closes_at = deadline::closes_at(&state.pool, bought_at).await?;
    Ok((closes_at > now).then(|| Purchase {
        id: id.to_owned(),
        offer,
        cents,
        closes_at,
    }))
}
