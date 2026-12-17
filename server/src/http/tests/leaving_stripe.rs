//! What must not be left behind at Stripe: a subscription without an account, a payment without a place, two payments for
//! the same thing.

use axum::http::{Method, StatusCode};
use serde_json::json;
use sqlx::PgPool;

use super::billing::{after_the_trial, checkout, plan, tell};
use super::stripe::{lifetime, subscription};
use super::{Api, count, sql};

const ACCOUNTS: &str = "SELECT count(*) FROM accounts";

async fn delete(api: &Api, session: &str) -> StatusCode {
    api.call(Method::DELETE, "/v1/me", Some(session), None).await.status
}

#[sqlx::test]
async fn deleting_the_account_stops_the_subscription_first(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let ended = subscription("cus_1", "canceled", "year");
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month"), ended]);

    api.stripe.goes_down(true);
    assert_eq!(delete(&api, &session).await, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(
        count(&pool, ACCOUNTS).await,
        1,
        "a subscription would go on without an account"
    );
    assert_eq!(plan(&api, &session).await, "free", "still signed in");

    api.stripe.goes_down(false);
    api.stripe.refuses_to_cancel(true);
    assert_ne!(delete(&api, &session).await, StatusCode::NO_CONTENT);
    assert_eq!(count(&pool, ACCOUNTS).await, 1, "it was not stopped: it would go on");

    api.stripe.refuses_to_cancel(false);
    assert_eq!(delete(&api, &session).await, StatusCode::NO_CONTENT);

    assert_eq!(count(&pool, ACCOUNTS).await, 0);
    assert_eq!(
        api.stripe.received(Method::DELETE, "/v1/subscriptions/sub_month").len(),
        2,
        "refused, then done"
    );
    assert_eq!(
        api.stripe.received(Method::DELETE, "/v1/subscriptions/sub_year").len(),
        0,
        "already over"
    );
    assert_eq!(api.stripe.open_pages(), 0, "nobody pays for an account that is gone");
}

#[sqlx::test]
async fn an_account_that_never_paid_goes_without_stripe(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.stripe.goes_down(true);
    assert_eq!(delete(&api, &session).await, StatusCode::NO_CONTENT);
    assert_eq!(count(&pool, ACCOUNTS).await, 0);
}

/// « Une seule fois, pour toujours » : supprimer son compte puis revenir ne la fait pas payer deux fois.
#[sqlx::test]
async fn a_lifetime_place_is_found_again_by_who_comes_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    assert_eq!(delete(&api, &session).await, StatusCode::NO_CONTENT);

    let session = api.sign_in("camille@example.fr").await;

    assert_eq!(plan(&api, &session).await, "lifetime");
}

/// Ce qui est payé de l'abonnement court jusqu'au bout, puis plus rien n'est prélevé (Mathis, 15 décembre 2026).
#[sqlx::test]
async fn buying_for_life_stops_the_subscription_at_the_end_of_its_period(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);

    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);
    tell(&api, "cus_1").await;

    assert_eq!(plan(&api, &session).await, "lifetime");
    assert!(
        api.stripe
            .received(Method::DELETE, "/v1/subscriptions/sub_month")
            .is_empty()
    );
    let stops = api.stripe.received(Method::POST, "/v1/subscriptions/sub_month");
    assert_eq!(stops.len(), 1, "once");
    assert_eq!(stops[0].field("cancel_at_period_end"), Some("true"));
    assert!(api.stripe.received(Method::POST, "/v1/refunds").is_empty());
    let billing = api.call(Method::GET, "/v1/billing", Some(&session), None).await;
    assert_eq!(billing.body["subscription"], json!(null));
}

/// Deux personnes paient la centième place en même temps : une place, un remboursement.
#[sqlx::test]
async fn the_hundred_and_first_payment_is_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let one = after_the_trial(&pool, &api).await;
    let two = api.sign_in("dominique@example.fr").await;
    sql(&pool, "UPDATE accounts SET trial_ends_at = now() - interval '1 day'").await;
    checkout(&api, &two, "lifetime").await;
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, place_taken_at) SELECT 'cus_x' || n, now() FROM generate_series(1, 99) n",
    )
    .await;
    api.stripe
        .has_pages(vec![lifetime("cus_1", "paid", false), lifetime("cus_2", "paid", false)]);

    let told = tokio::join!(tell(&api, "cus_1"), tell(&api, "cus_2"));

    assert_eq!(told, (StatusCode::OK, StatusCode::OK));
    let plans = [plan(&api, &one).await, plan(&api, &two).await];
    assert_eq!(plans.iter().filter(|plan| **plan == "lifetime").count(), 1, "{plans:?}");
    let given_back = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(given_back.len(), 1);
    let loser = if plans[0] == "lifetime" { "pi_cus_2" } else { "pi_cus_1" };
    assert_eq!(given_back[0].field("payment_intent"), Some(loser));
    assert!(
        given_back[0].headers.contains_key("idempotency-key"),
        "asked twice, given back once"
    );

    tell(&api, "cus_1").await;
    tell(&api, "cus_2").await;
    assert_eq!(
        api.stripe.received(Method::POST, "/v1/refunds").len(),
        1,
        "told again, nothing more"
    );
    assert_eq!([plan(&api, &one).await, plan(&api, &two).await], plans);
}
