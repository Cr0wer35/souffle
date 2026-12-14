//! `DELETE /v1/me`: nothing goes on at Stripe without an account. Stripe first: if it does not answer, nothing is
//! deleted and the app says so.

use uuid::Uuid;

use super::BillingState;
use super::customer;
use super::error::BillingError;
use crate::auth::account;

pub async fn delete_account(state: &BillingState, account_id: Uuid) -> Result<(), BillingError> {
    if let Some(stripe_id) = customer::find(&state.pool, account_id).await? {
        state.close_pages(&stripe_id).await?;
        for subscription in state.stripe.subscriptions(&stripe_id).await? {
            if !subscription.is_over() {
                state.stripe.cancel(&subscription.id).await?;
            }
        }
    }
    account::delete(&state.pool, &state.history_key, account_id).await?;
    Ok(())
}
