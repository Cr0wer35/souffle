//! One log line per request: method, route, status, duration and account id. Never a body, a query string or a
//! header: the query carries sign-in tokens, bodies carry dictated text.

use std::time::Duration;

use axum::extract::MatchedPath;
use axum::http::{Request, Response};
use tracing::Span;

pub fn span<B>(request: &Request<B>) -> Span {
    let route = request.extensions().get::<MatchedPath>().map_or_else(
        || request.uri().path().to_owned(),
        |matched| matched.as_str().to_owned(),
    );
    // `account_id` is filled by `SignedIn` once the session is known.
    tracing::info_span!("request", method = %request.method(), route = %route, account_id = tracing::field::Empty)
}

pub fn response<B>(response: &Response<B>, latency: Duration, _span: &Span) {
    tracing::info!(
        status = response.status().as_u16(),
        duration_ms = latency.as_millis() as u64,
        "request"
    );
}
