//! A withdrawal ends its access when it is asked, whatever becomes of the money, and each one stands on its own.

use axum::http::StatusCode;
use serde_json::json;
use sqlx::PgPool;

use super::billing::{after_the_trial, plan, tell};
use super::refunds::{DONE, OWED, RECEIVED, days_pass, sent, settle_by_hand, withdraw};
use super::stopping::subscriber;
use super::stripe::{lifetime, subscription, subscription_begun};
use super::withdrawal::{billing, days_ago};
use super::{Api, count};
use crate::billing::every_night;

/// Stripe absent : la demande est écrite, et l'accès s'arrête aussitôt, comme ce qui se renouvellerait. La nuit arrête
/// l'abonnement chez Stripe dès qu'il répond.
#[sqlx::test]
async fn access_ends_at_the_request_even_while_stripe_is_away(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.goes_down(true);

    let asked = withdraw(&api, &session).await;

    assert_eq!(asked.body["withdrawal"]["state"], "pending", "{}", asked.body);
    assert_eq!(
        plan(&api, &session).await,
        "free",
        "nothing is used of what is given back"
    );
    let shown = billing(&api, &session).await;
    assert_eq!(
        (&shown["subscription"], &shown["can_take_offer"]),
        (&json!(null), &json!(false)),
        "{shown}"
    );
    assert_eq!(
        (&shown["withdraw_until"], &shown["refund_cents"]),
        (&json!(null), &json!(null)),
        "« Renoncer » is not offered beside « en cours » for what it already covers: {shown}"
    );

    api.stripe.goes_down(false);
    every_night(&api.billing).await;
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    assert_eq!(plan(&api, &session).await, "free");
}

/// Le remboursement attend notre solde : l'abonnement est arrêté quand même, il ne se renouvelle pas.
#[sqlx::test]
async fn a_subscription_whose_refund_waits_is_cancelled_at_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refunds_wait(true);

    withdraw(&api, &session).await;

    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    assert_eq!(plan(&api, &session).await, "free");
    assert_eq!(billing(&api, &session).await["withdrawal"]["state"], "pending");
}

/// Remboursement refusé pour de bon (4xx à chaque fois) : l'abonnement est arrêté et ne se renouvelle pas quand même.
#[sqlx::test]
async fn a_refund_refused_for_good_still_ends_the_subscription(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription_begun("cus_1", "active", "year", days_ago(3))]);
    tell(&api, "cus_1").await;
    api.stripe.refuses_refunds(true);

    withdraw(&api, &session).await;
    every_night(&api.billing).await;

    assert_eq!(api.stripe.subscription("sub_year")["status"], "canceled");
    assert_eq!(plan(&api, &session).await, "free");
    let renews = "SELECT count(*) FROM customers WHERE state IS NOT NULL OR offer IS NOT NULL";
    assert_eq!(count(&pool, renews).await, 0, "nothing left to announce nor to renew");
    assert_eq!(billing(&api, &session).await["withdrawal"]["state"], "pending");
    sent(&api, OWED, 1).await;
}

/// Une demande à vie bloquée (deux échecs), réglée à la main ; puis un abonnement acheté et rendu dans ses 14 jours : il a
/// sa propre demande, son heure, son remboursement, son arrêt et son e-mail.
#[sqlx::test]
async fn a_new_purchase_withdrawn_opens_its_own_request(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    withdraw(&api, &session).await;
    // Parti avant de revenir : une course entre l'e-mail et le retour a son propre test
    // (`a_parti_sent_while_the_money_came_back_does_not_swallow_the_next`).
    sent(&api, DONE, 1).await;
    api.stripe.refund_fails("re_1");
    every_night(&api.billing).await;
    api.stripe.refund_fails("re_2");
    every_night(&api.billing).await;
    assert_eq!(api.stripe.refunds_of("pi_cus_1").len(), 2, "twice, then ours");
    settle_by_hand(&pool, "pi_cus_1").await;
    every_night(&api.billing).await;
    // Parti par carte, revenu, reparti, revenu : chaque fois dit, puis le règlement à la main.
    let parti = &sent(&api, DONE, 3).await[2];
    assert!(parti.text.contains("199\u{a0}€"), "{}", parti.text);
    assert!(parti.text.contains("autre moyen"), "{}", parti.text);
    assert_eq!(billing(&api, &session).await["withdrawal"]["state"], "sent");

    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    tell(&api, "cus_1").await;
    assert_eq!(billing(&api, &session).await["refund_cents"], 899);
    let asked = withdraw(&api, &session).await;

    assert_eq!(asked.status, StatusCode::OK, "{}", asked.body);
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    let requests = "SELECT count(DISTINCT asked_at) FROM departures WHERE action = 'withdraw'";
    assert_eq!(count(&pool, requests).await, 2, "its own request, its own time");
    let monthly = &sent(&api, DONE, 4).await[3];
    assert!(monthly.text.contains("8,99\u{a0}€"), "{}", monthly.text);
    assert!(monthly.text.contains("abonnement mensuel"), "{}", monthly.text);
    assert!(!monthly.text.contains("199"), "{}", monthly.text);
    // Chaque demande a son « reçue » : celle à vie, puis celle du mois.
    sent(&api, RECEIVED, 2).await;
}

/// Deux demandes en cours en même temps, l'une bloquée : la plus récente n'attend pas l'autre, et ce qui est montré les
/// compte toutes les deux.
#[sqlx::test]
async fn two_requests_under_way_are_each_taken_to_their_end(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    api.stripe.refuses_refund_of(Some("pi_cus_1"));
    withdraw(&api, &session).await;
    days_pass(&pool, 1).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    tell(&api, "cus_1").await;

    let asked = withdraw(&api, &session).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899, "not held by the blocked one");
    let shown = &asked.body["withdrawal"];
    assert_eq!(
        (&shown["state"], &shown["cents"], &asked.body["refunded_cents"]),
        (&json!("pending"), &json!(19_900 + 899), &json!(19_900 + 899)),
        "{shown}"
    );
    assert!(sent(&api, DONE, 1).await[0].text.contains("8,99\u{a0}€"));
    every_night(&api.billing).await;
    assert_eq!(
        count(&pool, "SELECT count(*) FROM departures WHERE done_at IS NULL").await,
        1,
        "the blocked one is still ours"
    );
}

/// Stripe ne répond plus à la lecture des factures : l'abonnement est arrêté quand même ; ce qu'il a facturé est relu
/// ensuite, et la demande n'est dite terminée qu'une fois relu.
#[sqlx::test]
async fn a_bill_that_cannot_be_read_does_not_hold_the_cancel(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.fails_to_list_invoices(true);
    withdraw(&api, &session).await;

    every_night(&api.billing).await;

    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    let ended = "SELECT count(*) FROM departures WHERE ended_at IS NOT NULL";
    assert_eq!(count(&pool, ended).await, 0, "what it billed is not read yet");
    api.stripe.fails_to_list_invoices(false);
    every_night(&api.billing).await;
    assert_eq!(count(&pool, ended).await, 1);
    assert_eq!(api.stripe.given_back("pi_month"), 899);
}
