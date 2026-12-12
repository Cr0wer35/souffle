//! The HTTP surface: routes, the error shape, the version gate and the request log.

pub mod client_ip;
pub mod error;
pub mod version;

#[cfg(test)]
mod tests;

use std::sync::Arc;

use axum::Router;
use axum::http::Request;
use axum::middleware::from_fn_with_state;
use tower_http::trace::TraceLayer;
use tracing::Span;

use crate::auth::AuthState;
use crate::auth::routes as auth_routes;
use version::AppVersion;

pub fn router(auth: AuthState, minimum_version: AppVersion, trust_forwarded_for: bool) -> Router {
    let v1 = auth_routes::api(auth).layer(from_fn_with_state(Arc::new(minimum_version), version::require_minimum));
    Router::new()
        .nest("/v1", v1)
        .merge(auth_routes::pages())
        .layer(from_fn_with_state(trust_forwarded_for, client_ip::attach))
        .layer(TraceLayer::new_for_http().make_span_with(request_span))
}

/// Method and path only: the query string carries sign-in tokens (`/auth/open?token=…`).
fn request_span<B>(request: &Request<B>) -> Span {
    tracing::info_span!("request", method = %request.method(), path = %request.uri().path())
}
