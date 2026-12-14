//! Reads at Stripe what a customer has, and writes it here. The only writer of a paid access: late, doubled or out of
//! order, the events all end up here and the result is what Stripe says now.

use super::BillingState;
use super::customer::{self, Written};
use super::error::BillingError;
use super::paid::{Bought, Paid, Running};

/// What a customer has after a reading.
#[derive(Debug, Default)]
pub struct Has {
    pub subscription: Option<Running>,
    pub lifetime: bool,
}

/// `None` for a customer that is not ours. Money taken for nothing is given back here: a payment past the last place, or
/// a second one by the same person. A failure on the way is tried again with the next event.
pub async fn customer(state: &BillingState, stripe_id: &str) -> Result<Option<Has>, BillingError> {
    let Some(started) = customer::reading_starts(&state.pool, stripe_id).await? else {
        return Ok(None);
    };
    let (subscriptions, pages) = tokio::try_join!(
        state.stripe.subscriptions(stripe_id),
        state.stripe.completed_pages(stripe_id)
    )?;
    let paid = Paid::of(&subscriptions, &pages);
    let place = match customer::write(&state.pool, stripe_id, &paid, started).await? {
        Written::Place => true,
        Written::NoPlace => false,
        // Une lecture plus récente a écrit, et agit elle-même.
        Written::TooLate => {
            return Ok(Some(Has {
                subscription: paid.subscription,
                lifetime: !paid.for_life.is_empty(),
            }));
        }
    };
    give_back(state, paid.for_life.iter().skip(usize::from(place))).await?;
    if place {
        for subscription in subscriptions.iter().filter(|subscription| !subscription.is_over()) {
            state.stripe.cancel(&subscription.id).await?;
        }
    }
    Ok(Some(Has {
        subscription: paid.subscription,
        lifetime: place,
    }))
}

async fn give_back(state: &BillingState, payments: impl Iterator<Item = &Bought>) -> Result<(), BillingError> {
    for bought in payments {
        state.stripe.refund(&bought.payment).await?;
        tracing::warn!("a lifetime payment was given back: no place left, or a second one");
    }
    Ok(())
}
