//! « Rester à moitié prix »: two months, once, for who pays by the month.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;

use super::billing::{after_the_trial, tell};
use super::stopping::{ask, subscriber};
use super::stripe::{lifetime, subscription};
use super::withdrawal::billing;
use super::{Api, sql};

fn halved(api: &Api) -> usize {
    let changes = api.stripe.received(Method::POST, "/v1/subscriptions/sub_month");
    changes
        .iter()
        .filter(|change| change.field("discounts[0][coupon]").is_some())
        .count()
}

#[sqlx::test]
async fn staying_takes_four_euros_fifty_off_the_next_two_months(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    assert_eq!(billing(&api, &session).await["can_take_offer"], true);

    let stayed = ask(&api, &session, "stay", None).await;

    assert_eq!(stayed.status, StatusCode::OK, "{}", stayed.body);
    assert_eq!(stayed.body["subscription"]["state"], "active");
    assert_eq!(stayed.body["can_take_offer"], false);
    let coupon = &api.stripe.received(Method::POST, "/v1/coupons")[0];
    // 8,99 € − 4,50 € = 4,49 €, what the app announces.
    for (field, value) in [
        ("amount_off", "450"),
        ("currency", "eur"),
        ("duration", "repeating"),
        ("duration_in_months", "2"),
    ] {
        assert_eq!(coupon.field(field), Some(value), "{field}");
    }
    assert_eq!(halved(&api), 1);
}

#[sqlx::test]
async fn the_offer_is_taken_once_for_ever(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;

    let (one, two) = tokio::join!(ask(&api, &session, "stay", None), ask(&api, &session, "stay", None));
    assert_eq!(
        (one.status, two.status),
        (StatusCode::OK, StatusCode::OK),
        "an answer that got lost can be asked again"
    );
    assert_eq!(halved(&api), 1, "two clicks, one discount");

    // Les deux mois sont passés : la remise n'y est plus, sa trace oui.
    let mut later = api.stripe.subscription("sub_month");
    later["discounts"] = json!([]);
    api.stripe.has_subscriptions(vec![later]);
    assert_eq!(
        ask(&api, &session, "stay", None).await.body["code"],
        "offer_unavailable"
    );

    // Parti, puis revenu avec un nouvel abonnement.
    let mut new = subscription("cus_1", "active", "month");
    new["id"] = json!("sub_new");
    api.stripe.has_subscriptions(vec![new]);
    tell(&api, "cus_1").await;
    assert_eq!(billing(&api, &session).await["can_take_offer"], false);
    assert_eq!(
        ask(&api, &session, "stay", None).await.body["code"],
        "offer_unavailable"
    );
    assert_eq!(halved(&api), 1);
}

#[sqlx::test]
async fn it_is_for_who_pays_by_the_month_and_only_them(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let change = |name: &str, value: Value| {
        let mut changed = subscription("cus_1", "active", "month");
        changed[name] = value;
        changed
    };
    for (why, subscriptions, pages) in [
        ("nothing", Vec::new(), Vec::new()),
        ("by the year", vec![subscription("cus_1", "active", "year")], Vec::new()),
        (
            "card refused",
            vec![subscription("cus_1", "past_due", "month")],
            Vec::new(),
        ),
        (
            "already stopped",
            vec![change("cancel_at", json!(4_000_000_000_i64))],
            Vec::new(),
        ),
        (
            "already discounted",
            vec![change("discounts", json!(["di_9"]))],
            Vec::new(),
        ),
        ("for life", Vec::new(), vec![lifetime("cus_1", "paid", false)]),
    ] {
        api.stripe.has_subscriptions(subscriptions);
        api.stripe.has_pages(pages);
        tell(&api, "cus_1").await;
        assert_eq!(billing(&api, &session).await["can_take_offer"], false, "{why}");
        let answer = ask(&api, &session, "stay", None).await;
        assert_eq!(
            (answer.status, &answer.body["code"]),
            (StatusCode::CONFLICT, &json!("offer_unavailable")),
            "{why}"
        );
    }
    assert!(api.stripe.received(Method::POST, "/v1/coupons").is_empty());
}

/// Un bon du même nom fait à la main, avec d'autres chiffres : le prix annoncé serait faux.
#[sqlx::test]
async fn a_coupon_that_is_not_ours_changes_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.has_coupon(json!({
        "id": "souffle_stay_two_months", "amount_off": null, "percent_off": 50, "currency": null,
        "duration_in_months": 2, "valid": true
    }));

    let answer = ask(&api, &session, "stay", None).await;

    assert_eq!(answer.body["code"], "upstream_unavailable", "{}", answer.body);
    assert_eq!(halved(&api), 0);
    assert_eq!(
        billing(&api, &session).await["can_take_offer"],
        true,
        "nothing was taken"
    );
}

/// Une remise prise pendant que la base ne répond pas est retrouvée chez Stripe : jamais deux fois.
#[sqlx::test]
async fn the_trace_is_kept_at_stripe(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stay", None).await;
    sql(
        &pool,
        "UPDATE customers SET stay_taken_at = NULL, is_discounted = false",
    )
    .await;

    tell(&api, "cus_1").await;

    assert_eq!(billing(&api, &session).await["can_take_offer"], false);
}
