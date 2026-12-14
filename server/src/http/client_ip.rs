//! Finds the client IP for the per-IP limits and hands it to the handlers as `ClientIp`.

use std::net::{IpAddr, SocketAddr};

use axum::extract::{ConnectInfo, Request, State};
use axum::middleware::Next;
use axum::response::Response;

use crate::auth::limits::ClientIp;

/// Behind our proxy (`trust_forwarded_for`), the last `X-Forwarded-For` entry is the one the proxy wrote:
/// entries before it come from the client and are never trusted.
pub async fn attach(
    State(trust_forwarded_for): State<bool>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    mut request: Request,
    next: Next,
) -> Response {
    let forwarded = trust_forwarded_for.then(|| last_forwarded_for(&request)).flatten();
    request
        .extensions_mut()
        .insert(ClientIp(forwarded.unwrap_or(peer.ip())));
    next.run(request).await
}

fn last_forwarded_for(request: &Request) -> Option<IpAddr> {
    let header = request.headers().get_all("x-forwarded-for").iter().next_back()?;
    header.to_str().ok()?.rsplit(',').next()?.trim().parse().ok()
}
