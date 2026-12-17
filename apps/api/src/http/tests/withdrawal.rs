//! Changing one's mind within 14 days: what can be given back, and that it goes back exactly once.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::format_description::well_known::Rfc3339;
use time::{Duration, OffsetDateTime};

use super::billing::{after_the_trial, plan, tell};
use super::billing_trouble::refunds;
use super::stopping::{ask, subscriber};
use super::stripe::{disputed, lifetime, lifetime_paid, renewed, subscription, subscription_begun};
use super::{Answer, Api, count, until};
use crate::billing::every_night;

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
    let renewed = renewed(subscription("cus_1", "active", "month"), days_ago(40));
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

    // Ouvert, la banque a l'argent pour l'instant : la demande reste possible, elle sera retenue. Perdu, il est rendu.
    for (status, cents) in [
        ("needs_response", json!(599)),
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

async fn withdraw(api: &Api, session: &str) -> Answer {
    ask(api, session, "withdraw", None).await
}

#[sqlx::test]
async fn withdrawing_gives_everything_back_and_ends_it_at_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;

    for time in ["once", "twice"] {
        let done = ask(&api, &session, "withdraw", Some(json!({ "reason": "works_badly" }))).await;
        assert_eq!(done.status, StatusCode::OK, "{time}: {}", done.body);
        assert_eq!(done.body["refunded_cents"], 899, "{time}");
        assert_eq!(done.body["subscription"], json!(null), "{time}");
        assert_eq!(done.body["withdraw_until"], json!(null), "{time}");
    }

    assert_eq!(refunds(&api), ["pi_month"]);
    let asked = &api.stripe.received(Method::POST, "/v1/refunds")[0];
    assert!(asked.headers.contains_key("idempotency-key"));
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    assert_eq!(plan(&api, &session).await, "free");
    let counted = "SELECT sum(times)::bigint FROM leaving_reasons WHERE action = 'withdraw' AND reason = 'works_badly'";
    assert_eq!(count(&pool, counted).await, 1);
}

#[sqlx::test]
async fn two_at_the_same_time_give_back_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;

    let both = tokio::join!(withdraw(&api, &session), withdraw(&api, &session));

    assert_eq!((both.0.status, both.1.status), (StatusCode::OK, StatusCode::OK));
    assert_eq!(
        (&both.0.body, &both.0.body["refunded_cents"]),
        (&both.1.body, &json!(899))
    );
    assert_eq!(refunds(&api).len(), 1);
}

/// L'argent est parti, la réponse s'est perdue : la demande suivante finit le travail sans rien rendre de plus.
#[sqlx::test]
async fn an_answer_lost_after_the_refund_does_not_give_back_twice(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.loses_the_answer_of_the_next_refund();

    assert_eq!(withdraw(&api, &session).await.body["withdrawal"]["state"], "pending");
    assert_eq!(
        api.stripe.subscription("sub_month")["status"],
        "canceled",
        "the access ends whatever the money does"
    );
    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 899, "{}", done.body);
    assert_eq!(done.body["withdrawal"]["state"], "sent");
    assert_eq!(refunds(&api).len(), 1);
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
}

#[sqlx::test]
async fn a_refund_without_its_end_is_finished_the_next_time(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_to_cancel(true);

    for _ in 0..2 {
        let asked = withdraw(&api, &session).await;
        assert_eq!(
            asked.body["withdrawal"]["state"], "sent",
            "the money apart: {}",
            asked.body
        );
        assert_eq!(asked.body["subscription"], json!(null), "{}", asked.body);
    }
    assert_eq!(api.stripe.subscription("sub_month")["status"], "active");
    let ended = "SELECT count(*) FROM departures WHERE ended_at IS NOT NULL";
    assert_eq!(count(&pool, ended).await, 0);
    api.stripe.refuses_to_cancel(false);
    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 899, "{}", done.body);
    assert_eq!(refunds(&api).len(), 1);
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    assert_eq!(count(&pool, ended).await, 1);
}

/// Personne ne redemande : la nuit finit ce qui a commencé, sous une autre clé que celle que Stripe a refusée.
#[sqlx::test]
async fn the_night_ends_what_was_begun(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    // Deux paiements : le premier rendu ne suffit pas à arrêter l'abonnement.
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "year")]);
    api.stripe.has_invoice("sub_year", "pi_month", days_ago(11));
    api.stripe.refuses_refund_of(Some("pi_month"));
    assert_eq!(withdraw(&api, &session).await.body["withdrawal"]["state"], "pending");
    assert_eq!(api.stripe.subscription("sub_year")["status"], "canceled");
    assert_eq!(
        api.stripe.given_back("pi_year"),
        8_499,
        "one refused does not hold the other"
    );
    api.stripe.refuses_refund_of(None);
    // Refusé pour de bon : la nuit ne redemande rien à Stripe d'elle-même (`support.sh retry`).
    every_night(&api.billing).await;
    assert_eq!(api.stripe.given_back("pi_month"), 0);
    assert_eq!(super::refunds::retry_by_hand(&pool, "pi_month").await, 1);

    every_night(&api.billing).await;

    assert_eq!(
        api.stripe.given_back("pi_month") + api.stripe.given_back("pi_year"),
        899 + 8_499
    );
    assert_eq!(api.stripe.subscription("sub_year")["status"], "canceled");
    assert_eq!(
        count(&pool, "SELECT count(*) FROM departures WHERE done_at IS NULL").await,
        0
    );
}

/// L'app se ferme pendant que Stripe répond : ce qui est commencé va au bout.
#[sqlx::test]
async fn an_app_that_leaves_does_not_stop_it_half_way(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.next_reading_takes(std::time::Duration::from_millis(200));

    tokio::select! {
        _ = withdraw(&api, &session) => panic!("the app waited"),
        () = until("Stripe is asked", async || api.stripe.is_being_read()) => {}
    }

    until("the withdrawal ends", async || {
        count(&pool, "SELECT count(*) FROM departures WHERE done_at IS NOT NULL").await == 1
    })
    .await;
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
}

/// Demandé à temps, le dernier soir, Stripe absent : la demande est écrite, montrée en cours, et la nuit la finit une
/// fois le délai passé, sans que personne ne redemande.
#[sqlx::test]
async fn stripe_away_gives_nothing_back_and_the_time_asked_still_counts(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.goes_down(true);
    let asked = withdraw(&api, &session).await;
    assert_eq!(
        (asked.status, &asked.body["withdrawal"]["state"]),
        (StatusCode::OK, &json!("pending")),
        "{}",
        asked.body
    );
    assert_eq!(
        plan(&api, &session).await,
        "free",
        "the access ends at the request, Stripe or not"
    );
    assert_eq!(
        count(&pool, "SELECT sum(times)::bigint FROM leaving_reasons").await,
        1,
        "counted when asked"
    );
    api.stripe.goes_down(false);

    let late = subscription_begun("cus_1", "active", "month", days_ago(30));
    api.stripe.has_subscriptions(vec![late]);
    assert_eq!(
        billing(&api, &session).await["withdrawal"]["state"],
        "pending",
        "past the days, still shown"
    );
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    assert_eq!(billing(&api, &session).await["withdrawal"]["state"], "sent");
}

#[sqlx::test]
async fn past_the_days_or_with_nothing_left_it_is_refused(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let closed = (StatusCode::CONFLICT, json!("withdraw_closed"));
    let refused = async |session: &str| {
        let answer = withdraw(&api, session).await;
        (answer.status, answer.body["code"].clone())
    };
    assert_eq!(refused(&session).await, closed, "never bought");
    let session = after_the_trial(&pool, &api).await;
    let renewed = renewed(subscription("cus_1", "active", "month"), days_ago(40));
    for (why, bought) in [
        ("renewed", renewed),
        ("20 days", subscription_begun("cus_1", "active", "year", days_ago(20))),
    ] {
        api.stripe.has_subscriptions(vec![bought]);
        assert_eq!(refused(&session).await, closed, "{why}");
    }
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.has_dispute("pi_month", "lost");
    assert_eq!(refused(&session).await, closed, "the bank gave the money back");
    api.stripe.has_dispute("pi_month", "won");
    api.stripe.was_refunded("pi_month");
    assert_eq!(refused(&session).await, closed, "given back by hand");
    assert!(refunds(&api).is_empty());
    assert_eq!(count(&pool, "SELECT count(*) FROM departures").await, 0);
}

#[sqlx::test]
async fn a_lifetime_place_is_given_back_and_stays_off_the_shelf(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    // L'abonnement d'avant s'est arrêté pour elle, acheté il y a moins de 14 jours lui aussi.
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    assert_eq!(plan(&api, &session).await, "lifetime");

    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 19_900 + 899, "{}", done.body);
    assert_eq!(done.body["lifetime_left"], 99);
    let mut given = refunds(&api);
    given.sort();
    assert_eq!(given, ["pi_cus_1", "pi_month"]);
    assert_eq!(plan(&api, &session).await, "free");
}

/// Un bon, ou une part déjà rendue à la main : ce qui a été payé et pas rendu, pas le prix affiché.
#[sqlx::test]
async fn what_was_really_paid_goes_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);

    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 599, "{}", done.body);
    assert_eq!(api.stripe.given_back("pi_month"), 899, "all of it, and no more");
    let asked = &api.stripe.received(Method::POST, "/v1/refunds")[0];
    assert_eq!(
        asked.field("amount"),
        Some("599"),
        "what is left, said: never more by mistake"
    );
}

/// Une demande restée sans effet (refusée, donc bloquée), puis un autre achat : la suivante rend le sien, et la première
/// repart une fois débloquée.
#[sqlx::test]
async fn what_is_bought_after_a_failed_try_goes_back_too(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_refunds(false);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);

    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 19_900 + 899, "{}", done.body);
    assert_eq!(plan(&api, &session).await, "free");
    assert_eq!(
        api.stripe.refunds_of("pi_cus_1").len(),
        1,
        "its own request, not held by the first"
    );
    assert_eq!(super::refunds::retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;
    assert_eq!(api.stripe.given_back("pi_month"), 899);
}

/// Stripe refuse pour de bon : rien n'est dit fait, et nous sommes prévenus.
#[sqlx::test]
async fn a_refund_that_stripe_refuses_is_told_to_us(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);

    assert_eq!(withdraw(&api, &session).await.body["withdrawal"]["state"], "pending");

    assert_eq!(
        api.stripe.subscription("sub_month")["status"],
        "canceled",
        "ended at the request, the money apart"
    );
    super::until("the alert", async || {
        let sent = api.mailer.sent.lock().unwrap();
        let alert = "Souffle\u{a0}: un remboursement demandé n’est pas parti";
        sent.iter()
            .any(|email| email.to == "mathis@example.fr" && email.subject == alert)
    })
    .await;
}

/// Le dernier soir, Stripe ne répond à rien : la demande est faite à temps quand même.
#[sqlx::test]
async fn asked_in_time_while_stripe_is_away_it_is_still_in_time_the_next_day(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let begun = "SELECT count(*) FROM departures WHERE action = 'withdraw' AND done_at IS NULL";
    api.stripe.goes_down(true);
    for _ in 0..2 {
        assert_eq!(withdraw(&api, &session).await.body["withdrawal"]["state"], "pending");
    }
    assert_eq!(count(&pool, begun).await, 1, "written once, from what was read last");
    api.stripe.goes_down(false);
    let late = subscription_begun("cus_1", "active", "month", days_ago(30));
    api.stripe.has_subscriptions(vec![late.clone()]);

    every_night(&api.billing).await;
    assert_eq!(refunds(&api), ["pi_month"], "the night finishes what was asked");

    // Passé le délai, une panne n'ouvre rien.
    let late_one = after_the_days(&pool, &api).await;
    api.stripe.goes_down(true);
    assert_eq!(withdraw(&api, &late_one).await.body["code"], "upstream_unavailable");
    assert_eq!(count(&pool, begun).await, 0);
}

/// The same person, whose new subscription is past its days.
async fn after_the_days(pool: &PgPool, api: &Api) -> String {
    let session = api.sign_in("camille@example.fr").await;
    let old = renewed(subscription("cus_1", "active", "month"), days_ago(40));
    api.stripe.has_subscriptions(vec![old]);
    tell(api, "cus_1").await;
    assert_eq!(count(pool, "SELECT count(*) FROM withdrawable").await, 0);
    session
}

/// Par mois depuis 40 jours, passé à l'année avant-hier : ce paiement-là ouvre ses 14 jours, pour son montant seulement.
#[sqlx::test]
async fn a_change_of_plan_opens_its_own_days(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let mut yearly = subscription_begun("cus_1", "active", "year", days_ago(2));
    yearly["created"] = json!(days_ago(40).unix_timestamp());
    yearly["latest_invoice"]["billing_reason"] = json!("subscription_update");
    api.stripe.has_subscriptions(vec![yearly]);
    api.stripe.has_invoice("sub_year", "pi_month", days_ago(40));
    assert_eq!(refund(&api, &session).await, 8_499);

    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 8_499, "{}", done.body);
    assert_eq!(refunds(&api), ["pi_year"]);
    assert_eq!(api.stripe.subscription("sub_year")["status"], "canceled");
}

/// À vie par-dessus un abonnement payé il y a plus de 14 jours : renoncer à vie rend l'accès à vie et laisse courir la
/// période payée, qui ne se renouvelle pas.
#[sqlx::test]
async fn withdrawing_the_lifetime_offer_leaves_the_paid_period(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![renewed(subscription("cus_1", "active", "month"), days_ago(40))]);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    assert_eq!(plan(&api, &session).await, "lifetime");

    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 19_900, "{}", done.body);
    assert_eq!(refunds(&api), ["pi_cus_1"]);
    let kept = api.stripe.subscription("sub_month");
    assert_eq!(
        (&kept["status"], kept["cancel_at"].is_null()),
        (&json!("active"), false)
    );
    assert_eq!(plan(&api, &session).await, "subscriber", "its paid days run");
    every_night(&api.billing).await;
    let stops = "SELECT count(*) FROM departures WHERE action = 'stop'";
    assert_eq!(
        count(&pool, stops).await,
        0,
        "we stopped it, nobody asked: no stop is acknowledged"
    );
}
