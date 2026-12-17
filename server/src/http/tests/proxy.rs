//! Whose address counts for the limits per network: the peer's, unless our proxy brought the request and says so with
//! its secret. A container beside the api on the proxy's network writes `X-Forwarded-For` as it likes.

use axum::http::{Method, StatusCode};
use serde_json::json;
use sqlx::PgPool;

use super::{Api, Setup, test_caps};
use crate::auth::limits::SignInCaps;

pub(super) const SECRET: &str = "the-proxy-secret-of-these-tests-0123456789";
const LINKS_PER_ADDRESS: u32 = 2;

/// An api where one network may ask for two links an hour, behind a proxy or, without a secret, on its own.
async fn api(pool: PgPool, proxy_secret: Option<&'static str>) -> Api {
    let caps = SignInCaps {
        links_per_ip_per_hour: LINKS_PER_ADDRESS,
        ..test_caps()
    };
    Api::with(
        pool,
        Setup {
            caps,
            proxy_secret,
            ..Setup::default()
        },
    )
    .await
}

/// Asks for a sign-in link, each time for another mailbox: only the network's limit can refuse.
async fn link(api: &Api, mailbox: u32, headers: &[(&str, &str)]) -> StatusCode {
    let body = json!({ "email": format!("visitor-{mailbox}@example.fr"), "device_name": "Mac de test" });
    api.call_with_headers(Method::POST, "/v1/auth/link", None, headers, Some(body))
        .await
        .status
}

/// As many links as one network may ask, each said to come from another visitor; then how the next one is answered.
async fn after_as_many_visitors_as_the_limit(api: &Api, proxy_header: Option<&str>) -> StatusCode {
    let ask = async |mailbox: u32| {
        let visitor = format!("203.0.113.{mailbox}");
        let mut headers = vec![("x-forwarded-for", visitor.as_str())];
        headers.extend(proxy_header.map(|said| ("x-souffle-proxy", said)));
        link(api, mailbox, &headers).await
    };
    for mailbox in 0..LINKS_PER_ADDRESS {
        assert_eq!(ask(mailbox).await, StatusCode::ACCEPTED);
    }
    ask(LINKS_PER_ADDRESS).await
}

#[sqlx::test]
async fn a_neighbour_that_writes_the_forwarded_address_itself_keeps_its_own_limit(pool: PgPool) {
    let api = api(pool, Some(SECRET)).await;

    let next = after_as_many_visitors_as_the_limit(&api, None).await;

    assert_eq!(next, StatusCode::TOO_MANY_REQUESTS);
}

#[sqlx::test]
async fn a_wrong_proxy_secret_changes_nothing(pool: PgPool) {
    let api = api(pool, Some(SECRET)).await;

    let next = after_as_many_visitors_as_the_limit(&api, Some("not-the-secret-of-the-proxy-at-all-0123456")).await;

    assert_eq!(next, StatusCode::TOO_MANY_REQUESTS);
}

#[sqlx::test]
async fn visitors_brought_by_the_proxy_each_have_their_own_limit(pool: PgPool) {
    let api = api(pool, Some(SECRET)).await;

    let next = after_as_many_visitors_as_the_limit(&api, Some(SECRET)).await;

    assert_eq!(next, StatusCode::ACCEPTED);
    // The last entry is the proxy's: one a visitor wrote before it does not make them somebody else. The first
    // visitor had one link left.
    let forged_first = [
        ("x-forwarded-for", "198.51.100.9, 203.0.113.0"),
        ("x-souffle-proxy", SECRET),
    ];
    assert_eq!(link(&api, 100, &forged_first).await, StatusCode::ACCEPTED);
    assert_eq!(link(&api, 101, &forged_first).await, StatusCode::TOO_MANY_REQUESTS);
}

/// A local run: no proxy, so no secret, and nothing a request says is believed.
#[sqlx::test]
async fn without_a_secret_configured_every_request_is_the_peers(pool: PgPool) {
    let api = api(pool, None).await;

    let next = after_as_many_visitors_as_the_limit(&api, Some(SECRET)).await;

    assert_eq!(next, StatusCode::TOO_MANY_REQUESTS);
}
