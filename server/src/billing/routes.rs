//! `/v1/billing`: what the signed-in person can buy, has bought, and manages.

use axum::body::Bytes;
use axum::extract::rejection::JsonRejection;
use axum::extract::{DefaultBodyLimit, State};
use axum::http::StatusCode;
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use serde::{Deserialize, Serialize};
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use super::BillingState;
use super::customer::{self, SubscriptionShown};
use super::error::BillingError;
use super::offer::Offer;
use super::reason::Reason;
use super::request::{self, Done, Request};
use super::{checkout, leaving, return_page, webhook};
use crate::auth::session::SignedIn;

pub fn api(state: BillingState) -> Router {
    Router::new()
        .route("/billing", get(show))
        .route("/billing/checkout", post(open_checkout))
        .route("/billing/portal", post(open_portal))
        .route("/billing/stop", post(stop))
        .route("/billing/resume", post(resume))
        .route("/billing/stay", post(stay))
        .route("/billing/withdraw", post(withdraw))
        // Ici et pas dans `auth` : un abonnement s'arrête avant que son compte disparaisse.
        .route("/me", delete(delete_account))
        .with_state(state)
}

/// Outside `/v1`: Stripe and browsers have no app version.
pub fn pages(state: BillingState) -> Router {
    Router::new()
        .route("/billing/done", get(return_page::done))
        .route("/billing/cancelled", get(return_page::cancelled))
        .route(
            "/stripe/webhook",
            post(webhook::receive).layer(DefaultBodyLimit::max(webhook::MOST_BYTES)),
        )
        .with_state(state)
}

#[derive(Serialize)]
struct Billing {
    /// Whether something can be bought here: without a Stripe key, the app shows no offer.
    is_open: bool,
    lifetime_left: i64,
    /// `None` without one: never subscribed, over, or bought for life.
    subscription: Option<SubscriptionShown>,
    /// The last second to change one's mind about a purchase (`deadline`): its day is the last day. `None` without one.
    #[serde(with = "time::serde::rfc3339::option")]
    withdraw_until: Option<OffsetDateTime>,
    /// What goes back to the card then, in cents. `None` with the one above.
    refund_cents: Option<i64>,
    /// Two months at half price, to stay.
    can_take_offer: bool,
}

impl Billing {
    async fn of(state: &BillingState, account_id: Uuid) -> Result<Self, BillingError> {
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
}

async fn show(State(state): State<BillingState>, signed_in: SignedIn) -> Result<Json<Billing>, BillingError> {
    Ok(Json(Billing::of(&state, signed_in.account_id).await?))
}

#[derive(Deserialize)]
struct CheckoutBody {
    offer: Offer,
}

/// A page of Stripe, to open in the browser.
#[derive(Serialize)]
struct Opened {
    url: String,
}

async fn open_checkout(
    State(state): State<BillingState>,
    signed_in: SignedIn,
    payload: Result<Json<CheckoutBody>, JsonRejection>,
) -> Result<Json<Opened>, BillingError> {
    let Json(body) = payload?;
    state.count_page(signed_in.account_id)?;
    let url = checkout::open(&state, signed_in.account_id, body.offer).await?;
    Ok(Json(Opened { url }))
}

async fn open_portal(State(state): State<BillingState>, signed_in: SignedIn) -> Result<Json<Opened>, BillingError> {
    state.count_page(signed_in.account_id)?;
    let stripe_id = customer::find(&state.pool, signed_in.account_id).await?;
    let stripe_id = stripe_id.ok_or(BillingError::NotACustomer)?;
    let back = format!("{}/billing/done", state.public_url);
    let url = state.stripe.portal(&stripe_id, &back).await?;
    Ok(Json(Opened { url }))
}

#[derive(Deserialize)]
struct LeaveBody {
    reason: Option<Reason>,
}

/// The reason is optional, and so is the body.
fn reason(body: &Bytes) -> Result<Option<Reason>, BillingError> {
    if body.is_empty() {
        return Ok(None);
    }
    // Pas le texte de serde : il répéterait ce qui a été envoyé.
    let body: LeaveBody = serde_json::from_slice(body)
        .map_err(|_| BillingError::InvalidRequest("expected {reason?}, one of the five".to_owned()))?;
    Ok(body.reason)
}

/// Answers what `GET /v1/billing` says once it is done.
async fn stop(
    State(state): State<BillingState>,
    signed_in: SignedIn,
    body: Bytes,
) -> Result<Json<Billing>, BillingError> {
    carry_out(&state, signed_in.account_id, Request::Stop(reason(&body)?)).await
}

async fn resume(State(state): State<BillingState>, signed_in: SignedIn) -> Result<Json<Billing>, BillingError> {
    carry_out(&state, signed_in.account_id, Request::Resume).await
}

async fn stay(State(state): State<BillingState>, signed_in: SignedIn) -> Result<Json<Billing>, BillingError> {
    carry_out(&state, signed_in.account_id, Request::Stay).await
}

/// What went back to the card, beside what `GET /v1/billing` says once it is done.
#[derive(Serialize)]
struct Withdrawn {
    refunded_cents: i64,
    #[serde(flatten)]
    billing: Billing,
}

async fn withdraw(
    State(state): State<BillingState>,
    signed_in: SignedIn,
    body: Bytes,
) -> Result<Json<Withdrawn>, BillingError> {
    let request = Request::Withdraw(reason(&body)?);
    state.count_page(signed_in.account_id)?;
    let refunded_cents = match request::carry_out(&state, signed_in.account_id, request).await? {
        Done::GivenBack { cents } => cents,
        Done::Changed => 0,
    };
    let billing = Billing::of(&state, signed_in.account_id).await?;
    Ok(Json(Withdrawn {
        refunded_cents,
        billing,
    }))
}

async fn carry_out(state: &BillingState, account_id: Uuid, request: Request) -> Result<Json<Billing>, BillingError> {
    state.count_page(account_id)?;
    request::carry_out(state, account_id, request).await?;
    Ok(Json(Billing::of(state, account_id).await?))
}

async fn delete_account(State(state): State<BillingState>, signed_in: SignedIn) -> Result<StatusCode, BillingError> {
    leaving::delete_account(&state, signed_in.account_id).await?;
    Ok(StatusCode::NO_CONTENT)
}

impl BillingState {
    fn count_page(&self, account_id: Uuid) -> Result<(), BillingError> {
        self.pages
            .allow(account_id)
            .then_some(())
            .ok_or(BillingError::TooManyPages)
    }
}
