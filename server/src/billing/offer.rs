//! What can be bought. The amounts live at Stripe, each price under a lookup key, so that test and live mode need no
//! setting of their own.

use serde::{Deserialize, Serialize};

/// What is offered, once, to a monthly subscriber about to leave: 8,99 € become 4,49 €. An amount and not a percentage:
/// Stripe does not say how it rounds half a cent.
pub struct HalfPrice;

impl HalfPrice {
    /// Its id at Stripe, the same in test and live mode.
    pub const COUPON: &str = "souffle_stay_two_months";
    pub const CENTS_OFF: i64 = 450;
    /// Counted by Stripe from the day it is taken: the next two monthly payments fall within.
    pub const MONTHS: u32 = 2;
}

/// The launch offer closes for good after these.
pub const LIFETIME_PLACES: i64 = 100;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Offer {
    Month,
    Year,
    /// Paid once; the same limits as the subscription.
    Lifetime,
}

impl Offer {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Month => "month",
            Self::Year => "year",
            Self::Lifetime => "lifetime",
        }
    }

    /// From our own tables.
    pub fn from_code(code: &str) -> Option<Self> {
        [Self::Month, Self::Year, Self::Lifetime]
            .into_iter()
            .find(|offer| offer.as_str() == code)
    }

    /// After « votre ».
    pub fn in_french(self) -> &'static str {
        match self {
            Self::Month => "abonnement mensuel",
            Self::Year => "abonnement annuel",
            Self::Lifetime => "accès à vie",
        }
    }

    pub fn lookup_key(self) -> &'static str {
        match self {
            Self::Month => "souffle_month",
            Self::Year => "souffle_year",
            Self::Lifetime => "souffle_lifetime",
        }
    }

    /// The amount of its price at Stripe (`deploy/stripe-setup.sh`), to count what comes in. Never charged from here.
    pub fn cents(self) -> i64 {
        match self {
            Self::Month => 899,
            Self::Year => 8_499,
            Self::Lifetime => 19_900,
        }
    }

    /// What it costs now: during the two months at half price, the price they pay.
    pub fn cents_now(self, is_discounted: bool) -> i64 {
        match is_discounted {
            true => self.cents() - HalfPrice::CENTS_OFF,
            false => self.cents(),
        }
    }

    /// Stripe's `mode` of the payment page.
    pub fn mode(self) -> &'static str {
        match self {
            Self::Month | Self::Year => "subscription",
            Self::Lifetime => "payment",
        }
    }
}
