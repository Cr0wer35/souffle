//! The HTTP surface: routes, the error shape, the version gate and the request log.

pub mod client_ip;
pub mod error;
mod health;
pub mod request_log;
pub mod version;

#[cfg(test)]
mod tests;

use std::sync::Arc;

use axum::Router;
use axum::middleware::from_fn_with_state;
use axum::routing::get;
use tower_http::trace::TraceLayer;

use crate::admin::AdminState;
use crate::admin::routes as admin_routes;
use crate::auth::AuthState;
use crate::auth::routes as auth_routes;
use crate::billing::BillingState;
use crate::billing::routes as billing_routes;
use crate::feedback::FeedbackState;
use crate::feedback::routes as feedback_routes;
use crate::relay::RelayState;
use crate::relay::routes as relay_routes;
use version::AppVersion;

pub fn router(
    auth: AuthState,
    relay: RelayState,
    billing: BillingState,
    feedback: FeedbackState,
    admin: AdminState,
    minimum_version: AppVersion,
    trust_forwarded_for: bool,
) -> Router {
    let health = Router::new()
        .route("/health", get(health::check))
        .route("/live", get(health::live))
        .with_state(auth.pool.clone());
    let v1 = auth_routes::api(auth)
        .merge(relay_routes::api(relay))
        .merge(feedback_routes::api(feedback))
        .merge(billing_routes::api(billing.clone()))
        .layer(from_fn_with_state(Arc::new(minimum_version), version::require_minimum))
        // Après la version : une page web n'est pas une version de l'app.
        .merge(admin_routes::api(admin));
    let trace = TraceLayer::new_for_http()
        .make_span_with(request_log::span)
        .on_request(())
        .on_response(request_log::response)
        .on_failure(());
    // `/health`, `/live` and the pages (`/auth/open`, `/billing/…`, `/stripe/webhook`) sit outside `/v1`: no version, no session.
    Router::new()
        .nest("/v1", v1)
        .merge(auth_routes::pages())
        .merge(billing_routes::pages(billing))
        .merge(health)
        .layer(from_fn_with_state(trust_forwarded_for, client_ip::attach))
        .layer(trace)
}
