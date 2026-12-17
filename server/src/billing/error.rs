use axum::extract::rejection::JsonRejection;
use reqwest::StatusCode;

use crate::auth::error::AuthError;

/// Why a call to Stripe gave no answer. Logged by kind and status only, never with a body.
#[derive(Debug, thiserror::Error)]
pub enum StripeFailure {
    #[error("Stripe: no API key configured")]
    MissingKey,
    #[error("Stripe: unreachable or timed out")]
    Unreachable,
    #[error("Stripe: answered {0}")]
    Refused(StatusCode),
    #[error("Stripe: its answer cannot be read")]
    Unreadable,
    #[error("Stripe: no active price under {0}")]
    MissingPrice(&'static str),
    #[error("Stripe: the refund did not go through")]
    RefundFailed,
    /// Failed twice, or nothing left on the payment while some is still owed: ours to settle by hand.
    #[error("Stripe: the refund can no longer be asked: settle it by hand")]
    RefundStuck,
    /// A payment owed back that Stripe refuses for good to show: nothing is known of it, nothing is written of it.
    #[error("Stripe: answered {0} when asked for a payment owed back")]
    PaymentHidden(StatusCode),
    /// Made by hand under our name, or archived.
    #[error("Stripe: the half-price coupon is not the one we announce")]
    WrongCoupon,
}

impl StripeFailure {
    /// Asking again would get the same answer: already done, or not possible.
    pub fn is_final(status: StatusCode) -> bool {
        matches!(
            status,
            StatusCode::BAD_REQUEST | StatusCode::PAYMENT_REQUIRED | StatusCode::NOT_FOUND
        )
    }
}

#[derive(Debug, thiserror::Error)]
pub enum BillingError {
    #[error("invalid request: {0}")]
    InvalidRequest(String),
    /// A subscription runs, or the lifetime offer was bought: the portal, not a second payment.
    #[error("this account already pays")]
    AlreadyPaid,
    /// A subscription whose card was refused: a new card, not a second subscription.
    #[error("the card of this account's subscription was refused")]
    CardRefused,
    #[error("every place of the launch offer is taken")]
    OfferClosed,
    /// Never went to the payment page: there is nothing to manage.
    #[error("no customer for this account")]
    NotACustomer,
    /// Nothing to stop, nor to take back: never subscribed, over, or bought for life.
    #[error("no subscription runs for this account")]
    NoSubscription,
    /// Not by the month, stopped, refused card, already discounted, or already taken once.
    #[error("the half-price offer is not for this account, or not any more")]
    OfferUnavailable,
    /// Too late, or nothing left to give back.
    #[error("nothing bought by this account can be given back now")]
    WithdrawClosed,
    #[error("this account is blocked")]
    Blocked,
    #[error("too many payment pages for this account")]
    TooManyPages,
    /// The header does not prove that the event comes from Stripe, now.
    #[error("the event is not signed by Stripe")]
    NotSigned,
    #[error("{0}")]
    Stripe(#[from] StripeFailure),
    /// Our own code failed on the way. What was asked is read again at Stripe the next time.
    #[error("the request stopped on its way")]
    Interrupted,
    #[error("{0}")]
    Auth(#[from] AuthError),
    #[error("database error: {0}")]
    Database(#[from] sqlx::Error),
}

impl From<JsonRejection> for BillingError {
    fn from(rejection: JsonRejection) -> Self {
        Self::InvalidRequest(rejection.body_text())
    }
}
