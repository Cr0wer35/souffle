//! `DELETE /v1/me`: nothing goes on at Stripe without an account. Stripe first: if it does not answer, nothing is
//! deleted and the app says so. A page paid at the last second is caught by `sync`.

use uuid::Uuid;

use super::BillingState;
use super::customer;
use super::error::{BillingError, StripeFailure};
use crate::auth::account;

pub async fn delete_account(state: &BillingState, account_id: Uuid) -> Result<(), BillingError> {
    let _turn = state.turns.of(account_id).await;
    if let Some(stripe_id) = customer::find(&state.pool, account_id).await? {
        if state.stripe.is_open() {
            stop_all(state, &stripe_id).await?;
        } else if customer::renews(&state.pool, account_id).await? {
            // Paiement débranché : seul ce qui continuerait d'être prélevé retient le compte.
            return Err(StripeFailure::MissingKey.into());
        }
    }
    account::delete(&state.pool, &state.history_key, account_id).await?;
    Ok(())
}

async fn stop_all(state: &BillingState, stripe_id: &str) -> Result<(), StripeFailure> {
    state.close_pages(stripe_id).await?;
    for subscription in state.stripe.subscriptions(stripe_id).await? {
        if !subscription.is_over() {
            state.stripe.cancel(&subscription.id).await?;
        }
    }
    Ok(())
}
