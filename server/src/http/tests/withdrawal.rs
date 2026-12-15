//! Changing one's mind within 14 days: what can be given back, and that it goes back exactly once.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::format_description::well_known::Rfc3339;
use time::{Duration, OffsetDateTime};

use super::Api;
use super::billing::{after_the_trial, tell};
use super::stripe::{disputed, lifetime, lifetime_paid, subscription, subscription_begun};

pub fn days_ago(days: i64) -> OffsetDateTime {
    OffsetDateTime::now_utc() - Duration::days(days)
}

pub async fn billing(api: &Api, session: &str) -> Value {
    let shown = api.call(Method::GET, "/v1/billing", Some(session), None).await;
    assert_eq!(shown.status, StatusCode::OK, "{}", shown.body);
    shown.body
}

/// What the app may write: how much goes back, while there is still time.
async fn refund(api: &Api, session: &str) -> Value {
    tell(api, "cus_1").await;
    let billing = billing(api, session).await;
    assert_eq!(billing["withdraw_until"].is_null(), billing["refund_cents"].is_null());
    billing["refund_cents"].clone()
}

#[sqlx::test]
async fn the_app_knows_until_when_and_how_much(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    assert_eq!(refund(&api, &session).await, json!(null), "nothing bought");

    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    assert_eq!(refund(&api, &session).await, 899);

    let until = billing(&api, &session).await["withdraw_until"].clone();
    let until = OffsetDateTime::parse(until.as_str().unwrap(), &Rfc3339).unwrap();
    let left = until - days_ago(10);
    assert!(
        left >= Duration::days(14) && left < Duration::days(20),
        "bought ten days ago: {until}"
    );
    assert_eq!(
        until.second(),
        59,
        "the last second of a day, so that its date is the last day"
    );
}

#[sqlx::test]
async fn the_fourteen_days_end_and_no_renewal_opens_them_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let mut renewed = subscription("cus_1", "active", "month");
    renewed["created"] = json!(days_ago(40).unix_timestamp());
    for (why, bought) in [
        ("renewed ten days ago", renewed),
        (
            "bought 20 days ago",
            subscription_begun("cus_1", "active", "year", days_ago(20)),
        ),
        (
            "bought long ago",
            subscription_begun("cus_1", "active", "year", days_ago(200)),
        ),
    ] {
        api.stripe.has_subscriptions(vec![bought]);
        assert_eq!(refund(&api, &session).await, json!(null), "{why}");
    }
    api.stripe.has_subscriptions(Vec::new());
    for (days, cents) in [(0, json!(19_900)), (13, json!(19_900)), (20, json!(null))] {
        api.stripe
            .has_pages(vec![lifetime_paid("cus_1", "paid", false, days_ago(days))]);
        assert_eq!(refund(&api, &session).await, cents, "for life, {days} days ago");
    }
}

/// Rien à rendre de ce qui l'a déjà été, à la main ou par la banque.
#[sqlx::test]
async fn only_what_is_still_ours_is_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.was_refunded_in_part("pi_month", 300);
    assert_eq!(refund(&api, &session).await, 599);

    for (status, cents) in [
        ("needs_response", json!(null)),
        ("won", json!(599)),
        ("lost", json!(null)),
    ] {
        api.stripe.has_dispute("pi_month", status);
        assert_eq!(refund(&api, &session).await, cents, "{status}");
    }
    api.stripe.has_subscriptions(Vec::new());
    api.stripe.has_dispute("pi_cus_1", "lost");
    api.stripe.has_pages(vec![disputed(lifetime("cus_1", "paid", false))]);
    assert_eq!(refund(&api, &session).await, json!(null), "taken back by the bank");
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", true)]);
    assert_eq!(refund(&api, &session).await, json!(null), "given back by hand");
}

/// Par mois puis par an le lendemain, sur le portail : deux paiements, un seul achat. Puis la formule à vie par-dessus.
#[sqlx::test]
async fn everything_bought_within_its_days_counts(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "year")]);
    api.stripe.has_invoice("sub_year", "pi_month", days_ago(11));
    assert_eq!(refund(&api, &session).await, 899 + 8_499);

    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    assert_eq!(
        refund(&api, &session).await,
        899 + 8_499 + 19_900,
        "the subscription stopped for it was bought less than 14 days ago too"
    );
}
