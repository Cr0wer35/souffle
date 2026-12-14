//! What a customer has paid for, from what Stripe lists. Pure: no I/O, so nothing depends on the order of events.

use serde::Serialize;
use time::{Duration, OffsetDateTime};

use super::offer::Offer;
use super::stripe::{CompletedPage, Money, Subscription};

/// The renewal may reach us late: nobody who pays is cut for that.
const SLACK: Duration = Duration::days(3);
/// After a refused card, time to change it.
const GRACE: Duration = Duration::days(7);

#[derive(Debug, PartialEq, Eq, Default)]
pub struct Paid {
    pub subscription: Option<Running>,
    /// The id of that subscription at Stripe: any other one is too many.
    pub kept: Option<String>,
    /// The lifetime offer, the oldest payment first. One is enough.
    pub for_life: Vec<Bought>,
}

#[derive(Debug, PartialEq, Eq)]
pub struct Bought {
    pub at: OffsetDateTime,
    /// Stripe's id, to give it back.
    pub payment: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Running {
    pub offer: Offer,
    pub state: State,
    /// What people read: the next payment, the end, or the end of the grace days.
    pub ends_at: OffsetDateTime,
    /// What gives access.
    pub paid_until: OffsetDateTime,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum State {
    Active,
    /// Cancelled: it runs until what is paid is used.
    Ending,
    CardRefused,
}

impl State {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Active => "active",
            Self::Ending => "ending",
            Self::CardRefused => "card_refused",
        }
    }
}

impl Paid {
    pub fn of(subscriptions: &[Subscription], pages: &[CompletedPage]) -> Self {
        let mut for_life: Vec<Bought> = pages.iter().filter_map(bought_for_life).collect();
        for_life.sort_by_key(|bought| bought.at);
        let running = subscriptions.iter().filter_map(|s| Some((running(s)?, s.id.clone())));
        let (subscription, kept) = running
            .max_by(|(one, one_id), (two, two_id)| (one.paid_until, one_id).cmp(&(two.paid_until, two_id)))
            .unzip();
        Self {
            subscription,
            kept,
            for_life,
        }
    }
}

/// `None` for those that give nothing: cancelled, never paid, given back, or in a state we do not know.
fn running(subscription: &Subscription) -> Option<Running> {
    if subscription.money != Money::Kept {
        return None;
    }
    let item = subscription.item()?;
    let offer = match item.price.recurring.as_ref()?.interval.as_str() {
        "month" => Offer::Month,
        "year" => Offer::Year,
        _ => return None,
    };
    let (state, ends_at, paid_until) = match (subscription.status.as_str(), subscription.cancel_at) {
        ("active" | "trialing", Some(end)) => (State::Ending, at(end)?, at(end)?),
        ("active" | "trialing", None) => {
            let renews_at = at(item.current_period_end)?;
            (State::Active, renews_at, renews_at + SLACK)
        }
        // La période affichée est déjà la suivante, celle qui n'est pas payée : la grâce part de son début.
        ("past_due", _) => {
            let grace_ends = at(item.current_period_start)? + GRACE;
            (State::CardRefused, grace_ends, grace_ends)
        }
        _ => return None,
    };
    Some(Running {
        offer,
        state,
        ends_at,
        paid_until,
    })
}

/// Paid, and still with us: neither given back nor taken back by the bank.
fn bought_for_life(page: &CompletedPage) -> Option<Bought> {
    let is_lifetime = page
        .metadata
        .get("offer")
        .is_some_and(|offer| offer == Offer::Lifetime.as_str());
    let payment = page.payment_intent.as_ref()?;
    let refunded = payment.latest_charge.as_ref()?.refunded;
    if !is_lifetime || page.payment_status != "paid" || refunded || page.taken_back {
        return None;
    }
    Some(Bought {
        at: at(page.created)?,
        payment: payment.id.clone(),
    })
}

fn at(seconds: i64) -> Option<OffsetDateTime> {
    OffsetDateTime::from_unix_timestamp(seconds).ok()
}

#[cfg(test)]
mod tests {
    use time::macros::datetime;

    use super::super::stripe::{Item, Price, Recurring};
    use super::*;

    const BEGUN: OffsetDateTime = datetime!(2026-12-01 10:00 UTC);
    const RENEWS: OffsetDateTime = datetime!(2027-01-01 10:00 UTC);

    fn subscription(status: &str, cancel_at: Option<OffsetDateTime>, interval: &str) -> Subscription {
        let recurring = Recurring {
            interval: interval.to_owned(),
        };
        let item = Item {
            current_period_start: BEGUN.unix_timestamp(),
            current_period_end: RENEWS.unix_timestamp(),
            price: Price {
                recurring: Some(recurring),
            },
        };
        Subscription::with(status, cancel_at.map(OffsetDateTime::unix_timestamp), item)
    }

    fn of(subscriptions: &[Subscription]) -> Option<(State, OffsetDateTime, OffsetDateTime)> {
        let running = Paid::of(subscriptions, &[]).subscription?;
        Some((running.state, running.ends_at, running.paid_until))
    }

    #[test]
    fn each_state_of_a_subscription_gives_its_days_and_no_more() {
        let end = datetime!(2026-12-20 10:00 UTC);
        let grace = BEGUN + Duration::days(7);
        let cases = [
            ("active", None, Some((State::Active, RENEWS, RENEWS + SLACK))),
            ("active", Some(end), Some((State::Ending, end, end))),
            ("past_due", None, Some((State::CardRefused, grace, grace))),
            ("canceled", None, None),
            ("unpaid", None, None),
            ("incomplete", None, None),
            ("incomplete_expired", None, None),
            ("paused", None, None),
            ("from_the_future", None, None),
        ];
        for (status, cancel_at, expected) in cases {
            assert_eq!(
                of(&[subscription(status, cancel_at, "month")]),
                expected,
                "{status} {cancel_at:?}"
            );
        }
    }

    #[test]
    fn the_one_that_lasts_longest_wins() {
        let ended = subscription("canceled", None, "month");
        let ending = subscription("active", Some(BEGUN + Duration::days(2)), "month");
        let yearly = subscription("active", None, "year");
        let paid = Paid::of(&[ended, ending, yearly], &[]);
        assert_eq!(
            paid.subscription.map(|s| (s.offer, s.state)),
            Some((Offer::Year, State::Active))
        );
    }

    #[test]
    fn a_price_of_another_rhythm_is_not_ours() {
        assert_eq!(of(&[subscription("active", None, "week")]), None);
    }
}
