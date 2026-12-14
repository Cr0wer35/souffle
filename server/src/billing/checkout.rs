//! Opens a payment page at Stripe, for somebody who does not pay yet.

use time::OffsetDateTime;
use uuid::Uuid;

use super::BillingState;
use super::customer;
use super::error::{BillingError, StripeFailure};
use super::offer::Offer;
use super::stripe::Return;
use super::sync;
use crate::auth::account;
use crate::auth::error::AuthError;
use crate::usage::access::Access;

pub async fn open(state: &BillingState, account_id: Uuid, offer: Offer) -> Result<String, BillingError> {
    let stripe_id = customer_of(state, account_id).await?;
    // Relu chez Stripe : un paiement tout juste passé n'est peut-être pas encore annoncé.
    let has = sync::customer(state, &stripe_id).await?.unwrap_or_default();
    if has.lifetime || (has.subscription.is_some() && offer != Offer::Lifetime) {
        return Err(BillingError::AlreadyPaid);
    }
    if offer == Offer::Lifetime && customer::lifetime_places_left(&state.pool).await? == 0 {
        return Err(BillingError::OfferClosed);
    }
    // Une page oubliée dans un onglet pourrait encore être payée : une seule reste ouverte.
    state.close_pages(&stripe_id).await?;
    let back = Return {
        success_url: &format!("{}/billing/done", state.public_url),
        cancel_url: &format!("{}/billing/cancelled", state.public_url),
    };
    Ok(state.stripe.payment_page(&stripe_id, offer, back).await?)
}

impl BillingState {
    pub(super) async fn close_pages(&self, stripe_id: &str) -> Result<(), StripeFailure> {
        for page in self.stripe.open_pages(stripe_id).await? {
            self.stripe.close_page(&page).await?;
        }
        Ok(())
    }
}

/// Its customer at Stripe, opened at the first visit. The account stays locked meanwhile: two clicks make one customer.
async fn customer_of(state: &BillingState, account_id: Uuid) -> Result<String, BillingError> {
    let mut tx = state.pool.begin().await?;
    let account = account::find_for_update(&mut tx, account_id)
        .await?
        .ok_or(AuthError::SignedOut)?;
    if account.access(OffsetDateTime::now_utc()) == Access::Blocked {
        return Err(BillingError::Blocked);
    }
    if let Some(stripe_id) = customer::find(&mut *tx, account_id).await? {
        return Ok(stripe_id);
    }
    let stripe_id = state
        .stripe
        .open_customer(&account.email, &account_id.to_string())
        .await?;
    customer::add(&mut tx, account_id, &stripe_id).await?;
    tx.commit().await?;
    Ok(stripe_id)
}
