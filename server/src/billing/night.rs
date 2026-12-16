//! What is done once a day, and at each start. In this order: what is finished or read again is then written about.

use super::BillingState;
use super::{acknowledgement, departure, leaving_link, owed, reason, refund, renewal, stopping, sync, withdrawal};

pub async fn every_night(state: &BillingState) {
    if state.stripe.is_open() {
        refund::follow(state, None).await;
        withdrawal::finish_all(state, None).await;
        refund::settle_for_nothing(state, None).await;
        stopping::confirm_all(state).await;
    }
    sync::everybody(state).await;
    renewal::announce(state).await;
    acknowledgement::send_owed(state, None).await;
    forget(state).await;
    match leaving_link::purge_expired(&state.pool).await {
        Ok(purged) => tracing::info!(purged, "expired links to leave purged"),
        Err(error) => tracing::error!(%error, "purge of expired links to leave failed"),
    }
}

/// What is kept three years, and the trace of who counted a reason (`reason::blur`).
async fn forget(state: &BillingState) {
    match departure::forget_old(&state.pool).await {
        Ok(deleted) => tracing::info!(deleted, "stops and withdrawals older than three years deleted"),
        Err(error) => tracing::error!(%error, "old stops and withdrawals not deleted"),
    }
    match owed::forget_old(&state.pool).await {
        Ok(deleted) => tracing::info!(
            deleted,
            "payments given back for nothing older than three years deleted"
        ),
        Err(error) => tracing::error!(%error, "old payments given back for nothing not deleted"),
    }
    if let Err(error) = reason::blur(&state.pool).await {
        tracing::error!(%error, "the counts of reasons were not written again");
    }
}
