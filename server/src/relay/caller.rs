//! The signed-in account behind a relay request, at most so many times a minute. Every relay route takes it, whatever it
//! answers next: a refusal writes a row too, and an app gone wrong must not fill the database with them.

use axum::extract::FromRequestParts;
use axum::http::request::Parts;
use uuid::Uuid;

use super::RelayState;
use super::error::RelayError;
use crate::auth::session::SignedIn;

/// Tokens, reports and text together: far above a person dictating without a pause during a meeting.
pub const CALLS_PER_MINUTE: u32 = 120;

pub struct Caller {
    pub account_id: Uuid,
}

impl FromRequestParts<RelayState> for Caller {
    type Rejection = RelayError;

    async fn from_request_parts(parts: &mut Parts, state: &RelayState) -> Result<Self, Self::Rejection> {
        let SignedIn { account_id, .. } = SignedIn::from_request_parts(parts, state).await?;
        if !state.calls.allow(account_id) {
            return Err(RelayError::TooManyCalls);
        }
        Ok(Self { account_id })
    }
}
