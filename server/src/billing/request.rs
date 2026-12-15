//! What an account asks of its subscription. One at a time for an account (`turns`), and to its end even when whoever
//! asked is gone: an app that closes must not leave a refund without its end.

use time::OffsetDateTime;
use tracing::Instrument;
use uuid::Uuid;

use super::BillingState;
use super::customer;
use super::error::BillingError;
use super::reason::Reason;
use super::stopping;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Request {
    Stop(Option<Reason>),
    Resume,
}

pub async fn carry_out(state: &BillingState, account_id: Uuid, request: Request) -> Result<(), BillingError> {
    let asked_at = OffsetDateTime::now_utc();
    let state = state.clone();
    let task = async move {
        let _turn = state.turns.of(account_id).await;
        in_turn(&state, account_id, request, asked_at).await
    };
    tokio::spawn(task.in_current_span())
        .await
        .map_err(|_| BillingError::Interrupted)?
}

async fn in_turn(
    state: &BillingState,
    account_id: Uuid,
    request: Request,
    asked_at: OffsetDateTime,
) -> Result<(), BillingError> {
    let stripe_id = customer::find(&state.pool, account_id)
        .await?
        .ok_or(BillingError::NoSubscription)?;
    match request {
        Request::Stop(reason) => stopping::stop(state, &stripe_id, reason, asked_at).await,
        Request::Resume => stopping::resume(state, &stripe_id).await,
    }
}
