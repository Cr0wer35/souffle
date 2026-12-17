//! What somebody sees of their subscription: the app, and the page opened from the site.

use serde::Serialize;
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use super::BillingState;
use super::customer::{self, SubscriptionShown};
use super::departure;
use super::refund;

#[derive(Serialize)]
pub struct Billing {
    /// Whether something can be bought here: without a Stripe key, the app shows no offer.
    pub is_open: bool,
    pub lifetime_left: i64,
    /// `None` without one: never subscribed, over, or bought for life.
    pub subscription: Option<SubscriptionShown>,
    /// The last second to change one's mind about a purchase (`deadline`): its day is the last day. `None` without one.
    #[serde(with = "time::serde::rfc3339::option")]
    pub withdraw_until: Option<OffsetDateTime>,
    /// What goes back to the card then, in cents. `None` with the one above.
    pub refund_cents: Option<i64>,
    /// Two months at half price, to stay.
    pub can_take_offer: bool,
    /// The withdrawals under way and those done within the day, together. `None` without one.
    pub withdrawal: Option<WithdrawalShown>,
}

#[derive(Serialize)]
pub struct WithdrawalShown {
    /// `pending`: one is asked and its money has not all left (Stripe away, our balance short, a refund that came back,
    /// a dispute); `sent`: every one's money left.
    pub state: &'static str,
    /// What goes back: of each one under way, what it owed when asked; of each one done, what went back.
    pub cents: i64,
    /// The last request.
    #[serde(with = "time::serde::rfc3339")]
    pub asked_at: OffsetDateTime,
    /// The first instant the law holds us to: 14 days from the oldest request under way (from the last one when all left).
    #[serde(with = "time::serde::rfc3339")]
    pub owed_by: OffsetDateTime,
}

impl Billing {
    pub async fn of(state: &BillingState, account_id: Uuid) -> Result<Self, sqlx::Error> {
        let withdrawable = customer::withdrawable(&state.pool, account_id).await?;
        Ok(Self {
            withdrawal: withdrawal(state, account_id).await?,
            is_open: state.stripe.is_open(),
            lifetime_left: customer::lifetime_places_left(&state.pool).await?,
            subscription: customer::subscription(&state.pool, account_id).await?,
            withdraw_until: withdrawable.as_ref().map(|open| open.closes_at - Duration::SECOND),
            refund_cents: withdrawable.map(|open| open.cents),
            can_take_offer: customer::can_take_offer(&state.pool, account_id).await?,
        })
    }

    /// A subscription not stopped yet, a purchase to give back, or a withdrawal whose money is on its way.
    pub fn has_something_to_leave(&self) -> bool {
        let can_stop = self.subscription.as_ref().is_some_and(SubscriptionShown::can_stop);
        can_stop || self.withdraw_until.is_some() || self.pending_withdrawal().is_some()
    }

    /// Asked, its money not left yet.
    pub fn pending_withdrawal(&self) -> Option<&WithdrawalShown> {
        self.withdrawal
            .as_ref()
            .filter(|withdrawal| withdrawal.state == WithdrawalShown::PENDING)
    }
}

impl WithdrawalShown {
    const PENDING: &str = "pending";
    const SENT: &str = "sent";
}

async fn withdrawal(state: &BillingState, account_id: Uuid) -> Result<Option<WithdrawalShown>, sqlx::Error> {
    let Some(stripe_id) = customer::find(&state.pool, account_id).await? else {
        return Ok(None);
    };
    let shown = departure::shown(&state.pool, &stripe_id).await?;
    let Some(last) = shown.iter().map(|request| request.asked_at).max() else {
        return Ok(None);
    };
    let oldest_pending = shown
        .iter()
        .filter(|request| !request.is_done)
        .map(|request| request.asked_at)
        .min();
    let cents = shown.iter().map(|request| match request.is_done {
        true => request.settled_cents,
        false => request.owed_cents,
    });
    Ok(Some(WithdrawalShown {
        state: match oldest_pending {
            Some(_) => WithdrawalShown::PENDING,
            None => WithdrawalShown::SENT,
        },
        cents: cents.sum(),
        asked_at: last,
        owed_by: oldest_pending.unwrap_or(last) + refund::OWED_WITHIN,
    }))
}
