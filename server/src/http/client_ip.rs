//! Finds the client IP for the per-IP limits and hands it to the handlers as `ClientIp`.

use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;

use axum::extract::{ConnectInfo, Request, State};
use axum::middleware::Next;
use axum::response::Response;
use hmac::{Hmac, KeyInit, Mac};
use sha2::Sha256;

use crate::auth::limits::ClientIp;

/// Written by our proxy on each request it passes on, in place of whatever the client sent under that name
/// (Traefik's `customRequestHeaders`, Caddy's `header_up`).
const PROXY_HEADER: &str = "x-souffle-proxy";

/// `SOUFFLE_PROXY_SECRET`, the value of that header. No `Debug`: a stray `{:?}` would print it.
#[derive(Clone)]
pub struct ProxySecret(Arc<[u8]>);

impl ProxySecret {
    /// A shorter secret could be found by trying.
    pub const MIN_CHARS: usize = 32;

    /// `None` when it is too short.
    pub fn new(secret: &str) -> Option<Self> {
        (secret.len() >= Self::MIN_CHARS).then(|| Self(secret.as_bytes().into()))
    }

    /// In constant time: both sides go through the same HMAC, and `verify_slice` never stops at the first difference.
    fn is(&self, said: &[u8]) -> bool {
        let mac = |message: &[u8]| {
            let mut mac = Hmac::<Sha256>::new_from_slice(&self.0).expect("HMAC takes a key of any length");
            mac.update(message);
            mac
        };
        mac(said).verify_slice(&mac(&self.0).finalize().into_bytes()).is_ok()
    }
}

/// The client is the peer, unless the request comes through our proxy: then it is the last `X-Forwarded-For` entry,
/// the one the proxy wrote; entries before it come from the client. The proxy proves itself with its secret: on the
/// network it shares with other containers, anyone can call the api and write `X-Forwarded-For`. Without a secret
/// configured (local runs), the peer is always the client.
pub async fn attach(
    State(proxy): State<Option<ProxySecret>>,
    ConnectInfo(peer): ConnectInfo<SocketAddr>,
    mut request: Request,
    next: Next,
) -> Response {
    let forwarded = proxy
        .filter(|secret| through_proxy(&request, secret))
        .and_then(|_| last_forwarded_for(&request));
    // Taken off in every case: no handler ever holds the secret, so none can log it or pass it on.
    request.headers_mut().remove(PROXY_HEADER);
    request
        .extensions_mut()
        .insert(ClientIp(forwarded.unwrap_or(peer.ip())));
    next.run(request).await
}

/// Said once: the proxy replaces what a client sent, it never adds to it.
fn through_proxy(request: &Request, secret: &ProxySecret) -> bool {
    let mut said = request.headers().get_all(PROXY_HEADER).iter();
    matches!((said.next(), said.next()), (Some(value), None) if secret.is(value.as_bytes()))
}

fn last_forwarded_for(request: &Request) -> Option<IpAddr> {
    let header = request.headers().get_all("x-forwarded-for").iter().next_back()?;
    header.to_str().ok()?.rsplit(',').next()?.trim().parse().ok()
}

#[cfg(test)]
mod tests {
    use axum::body::Body;
    use axum::extract::connect_info::MockConnectInfo;
    use axum::middleware::from_fn_with_state;
    use axum::routing::get;
    use axum::{Extension, Router};
    use http_body_util::BodyExt;
    use tower::ServiceExt;

    use super::*;

    const SECRET: &str = "the-secret-of-the-proxy-in-these-tests";
    const PEER: &str = "192.0.2.10";

    /// What a handler is given: the client's address, and the proxy's header if it were still there.
    async fn seen(Extension(ClientIp(ip)): Extension<ClientIp>, request: Request) -> String {
        let header = request.headers().get(PROXY_HEADER);
        format!("{ip} {}", header.map_or("-", |value| value.to_str().unwrap()))
    }

    /// What the handler saw of a request from `PEER` with these headers.
    async fn ask(secret: Option<&str>, headers: &[(&str, &str)]) -> String {
        let secret = secret.map(|secret| ProxySecret::new(secret).unwrap());
        let peer: SocketAddr = format!("{PEER}:50000").parse().unwrap();
        let router = Router::new()
            .route("/", get(seen))
            .layer(from_fn_with_state(secret, attach))
            .layer(MockConnectInfo(peer));
        let mut request = axum::http::Request::builder().uri("/");
        for (name, value) in headers {
            request = request.header(*name, *value);
        }
        let response = router.oneshot(request.body(Body::empty()).unwrap()).await.unwrap();
        String::from_utf8(response.into_body().collect().await.unwrap().to_bytes().to_vec()).unwrap()
    }

    #[tokio::test]
    async fn a_forwarded_address_without_the_proxys_secret_is_not_believed() {
        let forged = [("x-forwarded-for", "203.0.113.7")];
        assert_eq!(ask(Some(SECRET), &forged).await, format!("{PEER} -"));
    }

    #[tokio::test]
    async fn a_wrong_secret_proves_nothing() {
        for wrong in ["", "nope", &SECRET[1..], &format!("{SECRET}x"), &SECRET.to_uppercase()] {
            let forged = [("x-forwarded-for", "203.0.113.7"), (PROXY_HEADER, wrong)];
            assert_eq!(ask(Some(SECRET), &forged).await, format!("{PEER} -"), "{wrong:?}");
        }
    }

    #[tokio::test]
    async fn with_the_proxys_secret_the_client_is_the_last_forwarded_address() {
        let brought = [("x-forwarded-for", "198.51.100.1, 203.0.113.7"), (PROXY_HEADER, SECRET)];
        assert_eq!(ask(Some(SECRET), &brought).await, "203.0.113.7 -");
    }

    /// A client's own header beside the proxy's: no proxy of ours passes both on.
    #[tokio::test]
    async fn the_secret_said_twice_proves_nothing() {
        let twice = [
            ("x-forwarded-for", "203.0.113.7"),
            (PROXY_HEADER, SECRET),
            (PROXY_HEADER, SECRET),
        ];
        assert_eq!(ask(Some(SECRET), &twice).await, format!("{PEER} -"));
    }

    #[tokio::test]
    async fn through_the_proxy_without_a_forwarded_address_the_client_is_the_peer() {
        assert_eq!(ask(Some(SECRET), &[(PROXY_HEADER, SECRET)]).await, format!("{PEER} -"));
        let unreadable = [("x-forwarded-for", "unknown"), (PROXY_HEADER, SECRET)];
        assert_eq!(ask(Some(SECRET), &unreadable).await, format!("{PEER} -"));
    }

    /// Local runs: nothing is in front, so nothing is believed, whatever the request says.
    #[tokio::test]
    async fn without_a_secret_configured_the_client_is_always_the_peer() {
        let forged = [("x-forwarded-for", "203.0.113.7"), (PROXY_HEADER, SECRET)];
        assert_eq!(ask(None, &forged).await, format!("{PEER} -"));
    }

    #[test]
    fn a_short_secret_is_refused() {
        assert!(ProxySecret::new(&"x".repeat(ProxySecret::MIN_CHARS - 1)).is_none());
        assert!(ProxySecret::new(&"x".repeat(ProxySecret::MIN_CHARS)).is_some());
    }
}
