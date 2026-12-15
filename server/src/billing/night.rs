//! What is done once a day, and at each start. In this order: what is finished or read again is then written about.

use super::BillingState;
use super::{acknowledgement, departure, renewal, sync, withdrawal};

pub async fn every_night(state: &BillingState) {
    if state.stripe.is_open() {
        withdrawal::finish_all(state).await;
    }
    sync::everybody(state).await;
    renewal::announce(state).await;
    acknowledgement::send_owed(state, None).await;
    match departure::forget_old(&state.pool).await {
        Ok(deleted) => tracing::info!(deleted, "stops and withdrawals of last year deleted"),
        Err(error) => tracing::error!(%error, "old stops and withdrawals not deleted"),
    }
}
