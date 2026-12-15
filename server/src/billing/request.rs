//! What an account asks of its subscription. One at a time for an account (`turns`), and to its end even when whoever
//! asked is gone: an app that closes must not leave a refund without its end.

use time::OffsetDateTime;
use tracing::Instrument;
use uuid::Uuid;

use super::BillingState;
use super::customer;
use super::error::BillingError;
use super::reason::Reason;
use super::{acknowledgement, staying, stopping, withdrawal};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Request {
    Stop(Option<Reason>),
    Resume,
    /// Two months at half price.
    Stay,
    /// Within the 14 days of a purchase: all of it goes back.
    Withdraw(Option<Reason>),
}

/// What was done, all of it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Done {
    Changed,
    GivenBack { cents: i64 },
}

pub async fn carry_out(state: &BillingState, account_id: Uuid, request: Request) -> Result<Done, BillingError> {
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
) -> Result<Done, BillingError> {
    let stripe_id = customer::find(&state.pool, account_id).await?;
    let stripe_id = stripe_id.ok_or(match request {
        Request::Stop(_) | Request::Resume => BillingError::NoSubscription,
        Request::Stay => BillingError::OfferUnavailable,
        Request::Withdraw(_) => BillingError::WithdrawClosed,
    })?;
    let mut done = Done::Changed;
    match request {
        Request::Stop(reason) => stopping::stop(state, &stripe_id, reason, asked_at).await?,
        Request::Resume => stopping::resume(state, &stripe_id).await?,
        Request::Stay => staying::stay(state, account_id, &stripe_id).await?,
        Request::Withdraw(reason) => {
            let cents = withdrawal::withdraw(state, &stripe_id, reason, asked_at).await?;
            done = Done::GivenBack { cents };
        }
    }
    // Après la réponse : un e-mail lent ou refusé ne change rien à ce qui est fait.
    let state = state.clone();
    tokio::spawn(async move { acknowledgement::send_owed(&state, Some(&stripe_id)).await }.in_current_span());
    Ok(done)
}
