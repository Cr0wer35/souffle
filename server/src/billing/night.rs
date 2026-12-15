//! What is done once a day, and at each start.

use super::BillingState;
use super::{sync, withdrawal};

pub async fn every_night(state: &BillingState) {
    if state.stripe.is_open() {
        withdrawal::finish_all(state).await;
    }
    sync::everybody(state).await;
}
