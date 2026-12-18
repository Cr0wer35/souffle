//! The one error shape of the API: `{code, message}` with `code` from a closed list.
//! The app maps each code to a French sentence once (`SouffleAPIError`); `message` is for developers.

use axum::Json;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use serde::Serialize;
use time::OffsetDateTime;

use crate::admin::error::AdminError;
use crate::auth::error::AuthError;
use crate::billing::error::BillingError;
use crate::progress::ProgressError;
use crate::relay::error::RelayError;
use crate::usage::quota::Refusal;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorCode {
    InvalidRequest,
    InvalidLink,
    ExpiredLink,
    InvalidCode,
    RateLimited,
    SignedOut,
    UpgradeRequired,
    UpstreamUnavailable,
    /// Signed in, but not allowed: only the admin routes answer it.
    Forbidden,
    /// The admin routes, and the portal of somebody who never paid.
    NotFound,
    /// Blocked by us: only writing to us changes it.
    AccountBlocked,
    /// A subscription runs, or the lifetime offer was bought.
    AlreadyPaid,
    /// The card of its subscription was refused: the portal changes it.
    CardRefused,
    /// Nothing runs: nothing to stop, nor to take back.
    NoSubscription,
    /// The half-price offer to stay: taken already, or for another kind of subscription.
    OfferUnavailable,
    /// Past the 14 days of every purchase, or the money already went back.
    WithdrawClosed,
    /// Every place of the launch offer is taken.
    OfferClosed,
    /// A feedback sent without an account has no address to answer: the admin routes only.
    NoAddress,
    /// The free part of the week is used up: pay, or wait until `resets_at`, also in the body.
    WeeklyLimitReached {
        resets_at: OffsetDateTime,
    },
    /// The body also carries `resets_at`, the next midnight in Europe/Paris.
    DailyLimitReached {
        resets_at: OffsetDateTime,
    },
    /// The accounts that do not pay have used the day's budget together. Also carries `resets_at`.
    FreeBudgetReached {
        resets_at: OffsetDateTime,
    },
    /// A batch of progress made before the account's last reset. The body also carries the account's `epoch`.
    ProgressReset {
        epoch: i32,
    },
    Internal,
}

impl ErrorCode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::InvalidRequest => "invalid_request",
            Self::InvalidLink => "invalid_link",
            Self::ExpiredLink => "expired_link",
            Self::InvalidCode => "invalid_code",
            Self::RateLimited => "rate_limited",
            Self::SignedOut => "signed_out",
            Self::UpgradeRequired => "upgrade_required",
            Self::UpstreamUnavailable => "upstream_unavailable",
            Self::Forbidden => "forbidden",
            Self::NotFound => "not_found",
            Self::AccountBlocked => "account_blocked",
            Self::AlreadyPaid => "already_paid",
            Self::CardRefused => "card_refused",
            Self::NoSubscription => "no_subscription",
            Self::OfferUnavailable => "offer_unavailable",
            Self::WithdrawClosed => "withdraw_closed",
            Self::OfferClosed => "offer_closed",
            Self::NoAddress => "no_address",
            Self::WeeklyLimitReached { .. } => "weekly_limit_reached",
            Self::DailyLimitReached { .. } => "daily_limit_reached",
            Self::FreeBudgetReached { .. } => "free_budget_reached",
            Self::ProgressReset { .. } => "progress_reset",
            Self::Internal => "internal",
        }
    }

    fn status(self) -> StatusCode {
        match self {
            Self::InvalidRequest | Self::InvalidLink | Self::ExpiredLink | Self::InvalidCode => StatusCode::BAD_REQUEST,
            Self::RateLimited | Self::DailyLimitReached { .. } | Self::FreeBudgetReached { .. } => {
                StatusCode::TOO_MANY_REQUESTS
            }
            Self::WeeklyLimitReached { .. } => StatusCode::PAYMENT_REQUIRED,
            Self::AlreadyPaid
            | Self::CardRefused
            | Self::NoSubscription
            | Self::OfferUnavailable
            | Self::WithdrawClosed
            | Self::OfferClosed
            | Self::NoAddress
            | Self::ProgressReset { .. } => StatusCode::CONFLICT,
            Self::SignedOut => StatusCode::UNAUTHORIZED,
            Self::Forbidden | Self::AccountBlocked => StatusCode::FORBIDDEN,
            Self::NotFound => StatusCode::NOT_FOUND,
            Self::UpgradeRequired => StatusCode::UPGRADE_REQUIRED,
            Self::UpstreamUnavailable => StatusCode::SERVICE_UNAVAILABLE,
            Self::Internal => StatusCode::INTERNAL_SERVER_ERROR,
        }
    }
}

#[derive(Debug)]
pub struct ApiError {
    pub code: ErrorCode,
    pub message: String,
}

impl ApiError {
    pub fn new(code: ErrorCode, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
        }
    }

    /// Internal and provider failures keep their detail in the log (no address, token, code or text in it),
    /// and give the client a generic message.
    fn logged(code: ErrorCode, error: &dyn std::fmt::Display) -> Self {
        match code {
            ErrorCode::Internal => {
                tracing::error!(error = %error, "request failed");
                Self::new(code, "internal error")
            }
            ErrorCode::UpstreamUnavailable => {
                tracing::warn!(error = %error, "provider unavailable");
                Self::new(code, "a service Souffle relies on is unavailable")
            }
            _ => Self::new(code, error.to_string()),
        }
    }
}

#[derive(Serialize)]
struct ErrorBody<'a> {
    code: &'static str,
    message: &'a str,
    #[serde(skip_serializing_if = "Option::is_none", with = "time::serde::rfc3339::option")]
    resets_at: Option<OffsetDateTime>,
    #[serde(skip_serializing_if = "Option::is_none")]
    epoch: Option<i32>,
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let resets_at = match self.code {
            ErrorCode::DailyLimitReached { resets_at }
            | ErrorCode::WeeklyLimitReached { resets_at }
            | ErrorCode::FreeBudgetReached { resets_at } => Some(resets_at),
            _ => None,
        };
        let epoch = match self.code {
            ErrorCode::ProgressReset { epoch } => Some(epoch),
            _ => None,
        };
        let body = ErrorBody {
            code: self.code.as_str(),
            message: &self.message,
            resets_at,
            epoch,
        };
        (self.code.status(), Json(body)).into_response()
    }
}

impl From<AuthError> for ApiError {
    fn from(error: AuthError) -> Self {
        Self::logged(auth_code(&error), &error)
    }
}

fn auth_code(error: &AuthError) -> ErrorCode {
    match error {
        AuthError::InvalidRequest(_) => ErrorCode::InvalidRequest,
        AuthError::InvalidLink => ErrorCode::InvalidLink,
        AuthError::ExpiredLink => ErrorCode::ExpiredLink,
        AuthError::InvalidCode => ErrorCode::InvalidCode,
        AuthError::RateLimited => ErrorCode::RateLimited,
        AuthError::SignedOut => ErrorCode::SignedOut,
        AuthError::MailUnavailable(_) => ErrorCode::UpstreamUnavailable,
        AuthError::Database(_) => ErrorCode::Internal,
    }
}

impl IntoResponse for AuthError {
    fn into_response(self) -> Response {
        ApiError::from(self).into_response()
    }
}

impl From<RelayError> for ApiError {
    fn from(error: RelayError) -> Self {
        let code = match &error {
            RelayError::InvalidRequest(_) => ErrorCode::InvalidRequest,
            RelayError::UpstreamUnavailable(_) => ErrorCode::UpstreamUnavailable,
            RelayError::Refused(refusal) => refusal_code(refusal),
            RelayError::TooManyCalls => ErrorCode::RateLimited,
            RelayError::Auth(error) => auth_code(error),
            RelayError::Interrupted | RelayError::Database(_) => ErrorCode::Internal,
        };
        Self::logged(code, &error)
    }
}

fn refusal_code(refusal: &Refusal) -> ErrorCode {
    match *refusal {
        Refusal::Blocked => ErrorCode::AccountBlocked,
        Refusal::DailyLimitReached { resets_at } => ErrorCode::DailyLimitReached { resets_at },
        Refusal::WeeklyLimitReached { resets_at } => ErrorCode::WeeklyLimitReached { resets_at },
        Refusal::TooManyActiveMeetings | Refusal::BudgetHeld => ErrorCode::RateLimited,
        Refusal::FreeBudgetReached { resets_at, .. } => ErrorCode::FreeBudgetReached { resets_at },
    }
}

impl IntoResponse for RelayError {
    fn into_response(self) -> Response {
        ApiError::from(self).into_response()
    }
}

impl From<BillingError> for ApiError {
    fn from(error: BillingError) -> Self {
        let code = match &error {
            BillingError::InvalidRequest(_) | BillingError::NotSigned => ErrorCode::InvalidRequest,
            BillingError::AlreadyPaid => ErrorCode::AlreadyPaid,
            BillingError::CardRefused => ErrorCode::CardRefused,
            BillingError::NoSubscription => ErrorCode::NoSubscription,
            BillingError::OfferUnavailable => ErrorCode::OfferUnavailable,
            BillingError::WithdrawClosed => ErrorCode::WithdrawClosed,
            BillingError::OfferClosed => ErrorCode::OfferClosed,
            BillingError::NotACustomer => ErrorCode::NotFound,
            BillingError::Blocked => ErrorCode::AccountBlocked,
            BillingError::TooManyPages => ErrorCode::RateLimited,
            BillingError::Stripe(_) => ErrorCode::UpstreamUnavailable,
            BillingError::Auth(error) => auth_code(error),
            BillingError::Interrupted | BillingError::Database(_) => ErrorCode::Internal,
        };
        Self::logged(code, &error)
    }
}

impl IntoResponse for BillingError {
    fn into_response(self) -> Response {
        ApiError::from(self).into_response()
    }
}

impl From<AdminError> for ApiError {
    fn from(error: AdminError) -> Self {
        let code = match &error {
            AdminError::Auth(error) => auth_code(error),
            AdminError::Forbidden => ErrorCode::Forbidden,
            AdminError::NotFound => ErrorCode::NotFound,
            AdminError::NoAddress => ErrorCode::NoAddress,
            AdminError::Mail(_) => ErrorCode::UpstreamUnavailable,
            AdminError::InvalidRequest(_) => ErrorCode::InvalidRequest,
            AdminError::Database(_) => ErrorCode::Internal,
        };
        Self::logged(code, &error)
    }
}

impl IntoResponse for AdminError {
    fn into_response(self) -> Response {
        ApiError::from(self).into_response()
    }
}

impl From<ProgressError> for ApiError {
    fn from(error: ProgressError) -> Self {
        let code = match &error {
            ProgressError::InvalidRequest(_) => ErrorCode::InvalidRequest,
            ProgressError::Reset { epoch } => ErrorCode::ProgressReset { epoch: *epoch },
            ProgressError::RateLimited => ErrorCode::RateLimited,
            ProgressError::Database(_) => ErrorCode::Internal,
        };
        Self::logged(code, &error)
    }
}

impl IntoResponse for ProgressError {
    fn into_response(self) -> Response {
        ApiError::from(self).into_response()
    }
}
