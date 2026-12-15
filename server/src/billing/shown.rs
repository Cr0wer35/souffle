//! What somebody sees of their subscription: the app, and the page opened from the site.

use serde::Serialize;
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use super::BillingState;
use super::customer::{self, SubscriptionShown};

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
}

impl Billing {
    pub async fn of(state: &BillingState, account_id: Uuid) -> Result<Self, sqlx::Error> {
        let withdrawable = customer::withdrawable(&state.pool, account_id).await?;
        Ok(Self {
            is_open: state.stripe.is_open(),
            lifetime_left: customer::lifetime_places_left(&state.pool).await?,
            subscription: customer::subscription(&state.pool, account_id).await?,
            withdraw_until: withdrawable.as_ref().map(|open| open.closes_at - Duration::SECOND),
            refund_cents: withdrawable.map(|open| open.cents),
            can_take_offer: customer::can_take_offer(&state.pool, account_id).await?,
        })
    }

    /// A subscription not stopped yet, or a purchase to give back.
    pub fn has_something_to_leave(&self) -> bool {
        let can_stop = self.subscription.as_ref().is_some_and(SubscriptionShown::can_stop);
        can_stop || self.withdraw_until.is_some()
    }
}
