//! Paying when something goes wrong: a refused card, two payments at once, a dispute, a refund that Stripe refuses.

use std::time::Duration as Wait;

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::{Duration, OffsetDateTime};

use super::billing::{after_the_trial, checkout, plan, send_event, tell};
use super::budget::only_alert;
use super::stripe::{disputed, lifetime, subscription};
use super::{Api, Setup, count, sql, token_request};

/// Its period began ten days ago: the seven days of grace are over.
fn refused_for_good() -> Value {
    subscription("cus_1", "past_due", "month")
}

fn cancelled(api: &Api, subscription: &str) -> usize {
    let path = format!("/v1/subscriptions/{subscription}");
    api.stripe.received(Method::DELETE, &path).len()
}

pub fn refunds(api: &Api) -> Vec<String> {
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    asked
        .iter()
        .map(|refund| refund.field("payment_intent").unwrap().to_owned())
        .collect()
}

async fn billing(api: &Api, session: &str) -> Value {
    api.call(Method::GET, "/v1/billing", Some(session), None).await.body
}

/// Stripe essaie encore la carte pendant des semaines : l'abonnement reste là, et la personne doit pouvoir la changer.
#[sqlx::test]
async fn a_refused_card_can_still_be_changed_after_the_grace_days(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_subscriptions(vec![refused_for_good()]);
    tell(&api, "cus_1").await;

    assert_eq!(plan(&api, &session).await, "free");
    assert_eq!(billing(&api, &session).await["subscription"]["state"], "card_refused");
    assert_eq!(
        checkout(&api, &session, "year").await.body["code"],
        "card_refused",
        "nothing is paid: saying so would be false"
    );
    let portal = api.call(Method::POST, "/v1/billing/portal", Some(&session), None).await;
    assert_eq!(portal.status, StatusCode::OK);
    assert_eq!(checkout(&api, &session, "lifetime").await.status, StatusCode::OK);

    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "canceled", "month")]);
    tell(&api, "cus_1").await;
    assert_eq!(billing(&api, &session).await["subscription"], json!(null));
    assert_eq!(checkout(&api, &session, "year").await.status, StatusCode::OK);
}

/// Deux Mac, deux pages payées quand même : un seul abonnement reste, l'autre est rendu.
#[sqlx::test]
async fn a_second_subscription_is_stopped_and_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let mut yearly = subscription("cus_1", "active", "year");
    yearly["items"]["data"][0]["current_period_end"] =
        json!((OffsetDateTime::now_utc() + Duration::days(365)).unix_timestamp());
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month"), yearly]);

    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);
    tell(&api, "cus_1").await;

    assert_eq!((cancelled(&api, "sub_month"), cancelled(&api, "sub_year")), (1, 0));
    assert_eq!(refunds(&api), ["pi_month"]);
    assert_eq!(billing(&api, &session).await["subscription"]["offer"], "year");
}

/// Un ancien abonnement jamais réglé s'arrête quand un nouveau est payé ; il n'y a rien à rendre.
#[sqlx::test]
async fn an_unpaid_one_stops_beside_a_paid_one(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let unpaid = subscription("cus_1", "unpaid", "month");
    api.stripe
        .has_subscriptions(vec![unpaid, subscription("cus_1", "active", "year")]);

    tell(&api, "cus_1").await;

    assert_eq!(cancelled(&api, "sub_month"), 1);
    assert_eq!(refunds(&api), Vec::<String>::new());
}

/// La page était ouverte sur un autre Mac pendant la suppression.
#[sqlx::test]
async fn a_subscription_paid_after_the_account_is_gone_is_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.call(Method::DELETE, "/v1/me", Some(&session), None).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "year")]);

    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);

    assert_eq!(cancelled(&api, "sub_year"), 1);
    assert_eq!(refunds(&api), ["pi_year"]);
}

#[sqlx::test]
async fn no_page_stays_open_behind_an_account_that_goes(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let delete = async {
        tokio::time::sleep(Wait::from_millis(50)).await;
        api.call(Method::DELETE, "/v1/me", Some(&session), None).await.status
    };
    api.stripe.next_reading_takes(Wait::from_millis(300));

    let (_, deleted) = tokio::join!(checkout(&api, &session, "year"), delete);

    assert_eq!(deleted, StatusCode::NO_CONTENT);
    assert_eq!(api.stripe.open_pages(), 0);
}

/// Une première visite à la page de paiement pendant que Stripe traîne ne retient ni la dictée, ni la base.
#[sqlx::test]
async fn a_slow_stripe_holds_nobody_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    api.stripe.opening_a_customer_takes(Wait::from_millis(1_500));
    let dictate = async {
        tokio::time::sleep(Wait::from_millis(100)).await;
        let asked = std::time::Instant::now();
        let body = Some(token_request("dictation"));
        let token = api
            .call(Method::POST, "/v1/transcription/token", Some(&session), body)
            .await;
        assert_eq!(token.status, StatusCode::OK, "{}", token.body);
        asked.elapsed()
    };

    let (page, waited) = tokio::join!(checkout(&api, &session, "year"), dictate);

    assert_eq!(page.status, StatusCode::OK);
    assert!(waited < Wait::from_millis(1_000), "{waited:?}");
    let customer = &api.stripe.received(Method::POST, "/v1/customers")[0];
    assert!(
        customer.headers.contains_key("idempotency-key"),
        "asked twice, one customer"
    );
}

#[sqlx::test]
async fn a_payment_the_bank_takes_back_gives_nothing_unless_we_win(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    assert_eq!(plan(&api, &session).await, "lifetime");

    api.stripe.has_pages(vec![disputed(lifetime("cus_1", "paid", false))]);
    // Un litige ne nomme pas le client, seulement le paiement.
    let event = || {
        let object = json!({ "object": "dispute", "charge": "ch_cus_1", "payment_intent": "pi_cus_1" });
        json!({ "type": "charge.dispute.created", "livemode": false, "data": { "object": object } }).to_string()
    };
    for (status, then) in [
        ("needs_response", "free"),
        ("under_review", "free"),
        ("won", "lifetime"),
        ("lost", "free"),
        ("warning_closed", "lifetime"),
    ] {
        api.stripe.has_dispute("pi_cus_1", status);
        assert_eq!(send_event(&api, event()).await, StatusCode::OK);
        assert_eq!(plan(&api, &session).await, then, "{status}");
    }
    assert_eq!(refunds(&api), Vec::<String>::new(), "the bank already took it");
}

/// Remboursé à la main : l'accès s'arrête, et le prochain mois n'est pas prélevé.
#[sqlx::test]
async fn a_subscription_given_back_by_hand_ends(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    tell(&api, "cus_1").await;
    assert_eq!(plan(&api, &session).await, "subscriber");

    api.stripe.was_refunded("pi_month");
    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);

    assert_eq!(plan(&api, &session).await, "free");
    assert_eq!(cancelled(&api, "sub_month"), 1);
    assert_eq!(refunds(&api), Vec::<String>::new(), "already given back");
}

/// Stripe l'arrête à la fin de la période (réglage) : gagné, les jours payés reviennent.
#[sqlx::test]
async fn a_subscription_the_bank_takes_back_gives_nothing_unless_we_win(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    for (status, then) in [("needs_response", "free"), ("won", "subscriber"), ("lost", "free")] {
        api.stripe.has_dispute("pi_month", status);
        tell(&api, "cus_1").await;
        assert_eq!(plan(&api, &session).await, then, "{status}");
    }
    assert_eq!(cancelled(&api, "sub_month"), 0);
    assert_eq!(refunds(&api), Vec::<String>::new(), "the bank already took it");
}

/// Arrêté puis repris autrement : ses jours ont servi, il n'y a rien à rendre.
#[sqlx::test]
async fn a_subscription_that_was_ending_is_not_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut ending = subscription("cus_1", "active", "month");
    ending["cancel_at"] = json!((OffsetDateTime::now_utc() + Duration::days(2)).unix_timestamp());
    api.stripe
        .has_subscriptions(vec![ending, subscription("cus_1", "active", "year")]);

    tell(&api, "cus_1").await;

    assert_eq!((cancelled(&api, "sub_month"), cancelled(&api, "sub_year")), (1, 0));
    assert_eq!(refunds(&api), Vec::<String>::new());
}

/// Payé après l'offre à vie, sur une page restée ouverte ou au renouvellement : pour rien.
#[sqlx::test]
async fn a_subscription_paid_after_the_lifetime_offer_is_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let mut bought = lifetime("cus_1", "paid", false);
    bought["created"] = json!((OffsetDateTime::now_utc() - Duration::days(30)).unix_timestamp());
    api.stripe.has_pages(vec![bought]);
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);

    tell(&api, "cus_1").await;

    assert_eq!(plan(&api, &session).await, "lifetime");
    assert_eq!(cancelled(&api, "sub_month"), 1);
    assert_eq!(refunds(&api), ["pi_month"]);
}

#[sqlx::test]
async fn a_refund_refused_for_good_does_not_leave_a_subscription_renewing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut second = lifetime("cus_1", "paid", false);
    second["payment_intent"]["id"] = json!("pi_second");
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false), second]);
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.refuses_refunds(true);

    assert_eq!(
        tell(&api, "cus_1").await,
        StatusCode::OK,
        "asking again would change nothing"
    );

    // Ses jours payés courent, à côté de la place à vie, et il ne se renouvelle pas (Mathis, 15 décembre 2026).
    let stopped = api.stripe.received(Method::POST, "/v1/subscriptions/sub_month");
    assert_eq!(stopped[0].field("cancel_at_period_end"), Some("true"));
    assert_eq!(cancelled(&api, "sub_month"), 0);
}

/// « Les 100 places parties, l'offre ferme pour de bon » : une place rendue ne revient pas en vente.
#[sqlx::test]
async fn a_place_given_back_is_not_sold_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    for refunded in [false, true] {
        api.stripe.has_pages(vec![lifetime("cus_1", "paid", refunded)]);
        tell(&api, "cus_1").await;
        assert_eq!(billing(&api, &session).await["lifetime_left"], 99, "{refunded}");
    }
    assert_eq!(plan(&api, &session).await, "free");
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, place_taken_at) SELECT 'cus_x' || n, now() FROM generate_series(1, 99) n",
    )
    .await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    assert_eq!(plan(&api, &session).await, "lifetime", "its own place is still its own");
}

/// Le paiement a été débranché : qui n'a rien en cours peut toujours partir.
#[sqlx::test]
async fn without_a_stripe_key_only_a_running_subscription_holds_an_account(pool: PgPool) {
    let setup = Setup {
        stripe_key: false,
        ..Setup::default()
    };
    let api = Api::with(pool.clone(), setup).await;
    let session = api.sign_in("camille@example.fr").await;
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, account_id, offer, state, ends_at, paid_until)
         SELECT 'cus_1', id, 'month', 'active', now() + interval '9 days', now() + interval '12 days' FROM accounts",
    )
    .await;
    let delete = || api.call(Method::DELETE, "/v1/me", Some(&session), None);
    assert_eq!(delete().await.status, StatusCode::SERVICE_UNAVAILABLE);

    sql(
        &pool,
        "UPDATE customers SET offer = NULL, state = NULL, ends_at = NULL, paid_until = NULL",
    )
    .await;
    assert_eq!(delete().await.status, StatusCode::NO_CONTENT);
    assert_eq!(count(&pool, "SELECT count(*) FROM accounts").await, 0);
}

/// Les annonces de Stripe se sont perdues : la relecture de la nuit remet tout d'accord, même si un client pose problème.
#[sqlx::test]
async fn every_night_everybody_is_read_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, created_at) VALUES ('cus_before', now() - interval '1 day')",
    )
    .await;
    api.stripe.has_trouble_with("cus_before");
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);

    crate::billing::sync::everybody(&api.billing).await;

    assert_eq!(plan(&api, &session).await, "subscriber");
    assert_eq!(
        only_alert(&api).await,
        "mathis@example.fr Souffle\u{a0}: des paiements n’ont pas été relus"
    );
}
