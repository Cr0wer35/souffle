//! What is done once a day, and at each start. In this order: what is finished or read again is then written about.

use super::BillingState;
use super::{acknowledgement, departure, leaving_link, refund, renewal, stopping, sync, withdrawal};

pub async fn every_night(state: &BillingState) {
    if state.stripe.is_open() {
        refund::follow(state, None).await;
        withdrawal::finish_all(state, None).await;
        stopping::confirm_all(state).await;
    }
    sync::everybody(state).await;
    renewal::announce(state).await;
    acknowledgement::send_owed(state, None).await;
    match departure::forget_old(&state.pool).await {
        Ok(deleted) => tracing::info!(deleted, "stops and withdrawals of last year deleted"),
        Err(error) => tracing::error!(%error, "old stops and withdrawals not deleted"),
    }
    match leaving_link::purge_expired(&state.pool).await {
        Ok(purged) => tracing::info!(purged, "expired links to leave purged"),
        Err(error) => tracing::error!(%error, "purge of expired links to leave failed"),
    }
}
