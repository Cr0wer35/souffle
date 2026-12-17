//! `POST /stripe/webhook`: Stripe says that something changed. Only the name of the customer is taken from the event.

use axum::body::Bytes;
use axum::extract::State;
use axum::http::{HeaderMap, StatusCode};
use serde::Deserialize;
use time::OffsetDateTime;
use tracing::Instrument;

use super::BillingState;
use super::error::{BillingError, StripeFailure};
use super::{acknowledgement, refund, sync, withdrawal};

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
    /// Absent from what is about no customer, and from a dispute.
    customer: Option<String>,
    payment_intent: Option<String>,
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
    let object = event.data.object;
    let stripe_id = match (object.customer, object.payment_intent) {
        (Some(stripe_id), _) => Some(stripe_id),
        (None, Some(payment)) => state.stripe.customer_of(&payment).await?,
        (None, None) => None,
    };
    let Some(stripe_id) = stripe_id else {
        return Ok(StatusCode::OK);
    };
    // Ce qui était déjà dû pour rien, avant la lecture qui en ajoute : un litige ouvert dessus se sait aussitôt.
    refund::settle_for_nothing(&state, Some(&stripe_id)).await;
    if sync::customer(&state, &stripe_id).await?.is_none() {
        // Après une restauration, il faut le rattacher à la main (`deploy/RUNNING.md`).
        tracing::warn!(customer = stripe_id, "an event for a customer we do not know");
    }
    // Un remboursement a pu partir, attendre ou revenir : relu, ce qu'il laisse en cours repris, et ce qui finit dit aussitôt.
    refund::follow(&state, Some(&stripe_id)).await;
    withdrawal::finish_all(&state, Some(&stripe_id)).await;
    // À part : un e-mail lent ne fait pas répéter l'événement par Stripe.
    tokio::spawn(async move { acknowledgement::send_owed(&state, Some(&stripe_id)).await }.in_current_span());
    Ok(StatusCode::OK)
}
