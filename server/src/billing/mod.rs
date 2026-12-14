//! Paying: a subscription or the lifetime offer, through Stripe's own pages. No card number comes here.
//!
//! Access comes from what Stripe says when asked (`sync`), never from the app, from the page people come back to, nor
//! from what a webhook carries. Test mode only: the server does not start with a live key (`stripe::SecretKey`).

pub mod checkout;
pub mod customer;
pub mod error;
pub mod leaving;
pub mod offer;
pub mod paid;
pub mod return_page;
pub mod routes;
pub mod signature;
pub mod stripe;
pub mod sync;
pub mod webhook;

use std::sync::Arc;

use axum::extract::FromRef;
use sqlx::PgPool;
use uuid::Uuid;

use crate::auth::trial_history::HistoryKey;
use crate::rate_limit::RateLimiter;
use signature::WebhookSecret;
use stripe::Stripe;

/// Payment pages and portals together, for one account: each one is several calls to Stripe.
pub const PAGES_PER_HOUR: u32 = 20;

#[derive(Clone)]
pub struct BillingState {
    pub pool: PgPool,
    pub stripe: Arc<Stripe>,
    /// Without it, no event is believed.
    pub webhook_secret: Option<WebhookSecret>,
    /// Where Stripe sends people back.
    pub public_url: Arc<str>,
    /// For `leaving`.
    pub history_key: HistoryKey,
    /// `PAGES_PER_HOUR` for each account.
    pub pages: Arc<RateLimiter<Uuid>>,
}

impl FromRef<BillingState> for PgPool {
    fn from_ref(state: &BillingState) -> Self {
        state.pool.clone()
    }
}
