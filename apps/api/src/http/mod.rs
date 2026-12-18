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
use crate::auth::invitation_form;
use crate::auth::routes as auth_routes;
use crate::billing::routes as billing_routes;
use crate::billing::{BillingState, leaving_site};
use crate::feedback::FeedbackState;
use crate::feedback::routes as feedback_routes;
use crate::progress::ProgressState;
use crate::progress::routes as progress_routes;
use crate::relay::RelayState;
use crate::relay::routes as relay_routes;
use crate::windows::WindowsState;
use crate::windows::routes as windows_routes;
use client_ip::ProxySecret;
use version::AppVersion;

/// What each part of the API needs, built once by `main`.
pub struct Services {
    pub auth: AuthState,
    pub relay: RelayState,
    pub billing: BillingState,
    pub feedback: FeedbackState,
    pub progress: ProgressState,
    pub admin: AdminState,
    pub windows: WindowsState,
}

/// `proxy`: the secret of the proxy in front, whose `X-Forwarded-For` is then believed; none for a local run.
pub fn router(services: Services, minimum_version: AppVersion, proxy: Option<ProxySecret>) -> Router {
    let Services {
        auth,
        relay,
        billing,
        feedback,
        progress,
        admin,
        windows,
    } = services;
    let health = Router::new()
        .route("/health", get(health::check))
        .route("/live", get(health::live))
        .with_state(auth.pool.clone());
    let invitations = invitation_form::api(auth.clone());
    let v1 = auth_routes::api(auth)
        .merge(relay_routes::api(relay))
        .merge(feedback_routes::api(feedback))
        .merge(progress_routes::api(progress))
        .merge(billing_routes::api(billing.clone()))
        .layer(from_fn_with_state(Arc::new(minimum_version), version::require_minimum))
        // Après la version : une page web n'est pas une version de l'app.
        .merge(admin_routes::api(admin))
        .merge(windows_routes::api(windows))
        .merge(invitations)
        .merge(leaving_site::api(billing.clone()));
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
        .layer(from_fn_with_state(proxy, client_ip::attach))
        .layer(trace)
}
