//! `POST /stripe/webhook`: Stripe says that something changed. Only the name of the customer is taken from the event.

use axum::body::Bytes;
use axum::extract::State;
use axum::http::{HeaderMap, StatusCode};
use serde::Deserialize;
use time::OffsetDateTime;

use super::BillingState;
use super::error::{BillingError, StripeFailure};
use super::sync;

/// The largest event we read. Axum answers 413 past it.
pub const MOST_BYTES: usize = 1024 * 1024;

#[derive(Deserialize)]
struct Event {
    livemode: bool,
    data: Data,
}

#[derive(Deserialize)]
struct Data {
    object: Object,
}

#[derive(Deserialize)]
struct Object {
    /// Absent from what is about no customer.
    customer: Option<String>,
}

/// Anything but a success makes Stripe send the event again, for three days.
pub async fn receive(
    State(state): State<BillingState>,
    headers: HeaderMap,
    body: Bytes,
) -> Result<StatusCode, BillingError> {
    let secret = state.webhook_secret.as_ref().ok_or(StripeFailure::MissingKey)?;
    let signature = headers.get("stripe-signature").and_then(|value| value.to_str().ok());
    if !secret.signed(signature.unwrap_or_default(), &body, OffsetDateTime::now_utc()) {
        return Err(BillingError::NotSigned);
    }
    let event: Event = serde_json::from_slice(&body).map_err(|_| BillingError::InvalidRequest("event".to_owned()))?;
    if event.livemode {
        return Err(BillingError::InvalidRequest("test mode only".to_owned()));
    }
    if let Some(stripe_id) = event.data.object.customer {
        sync::customer(&state, &stripe_id).await?;
    }
    Ok(StatusCode::OK)
}
