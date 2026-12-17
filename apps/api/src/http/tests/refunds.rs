//! What becomes of the money once a withdrawal is asked: said as it is, followed until it arrives, never forgotten.

use axum::http::{Method, StatusCode};
use serde_json::json;
use sqlx::PgPool;

use super::billing::{after_the_trial, checkout, plan, send_event, tell};
use super::stopping::{ask, subscriber};
use super::stripe::{lifetime, subscription, subscription_begun};
use super::withdrawal::days_ago;
use super::{Answer, Api, count, sql, until};
use crate::billing::every_night;
use crate::email::Email;

pub const DONE: &str = "Votre rétractation est enregistrée";
pub const RECEIVED: &str = "Votre rétractation est bien reçue";
pub const OWED: &str = "Souffle\u{a0}: un remboursement demandé n’est pas parti";

pub async fn withdraw(api: &Api, session: &str) -> Answer {
    ask(api, session, "withdraw", None).await
}

/// What `deploy/support.sh settle` runs, for a payment (`pi_…`) or a request (its id): paid back outside Stripe, what
/// is left of each. How many payments it settled.
pub async fn settle_by_hand(pool: &PgPool, target: &str) -> usize {
    let settled = sqlx::query("SELECT settled_payment FROM settle_by_hand($1, 'virement', 'test')")
        .bind(target)
        .fetch_all(pool)
        .await
        .unwrap();
    settled.len()
}

/// What `deploy/support.sh retry` runs: the block lifted for one more ask of Stripe. How many payments it lifted.
pub async fn retry_by_hand(pool: &PgPool, target: &str) -> usize {
    let retried = sqlx::query("SELECT retried_payment FROM retry_by_hand($1)")
        .bind(target)
        .fetch_all(pool)
        .await
        .unwrap();
    retried.len()
}

/// The refunds asked of Stripe so far.
fn asked_of_stripe(api: &Api) -> usize {
    api.stripe.received(Method::POST, "/v1/refunds").len()
}

/// The id of the only withdrawal asked.
pub async fn request_id(pool: &PgPool) -> String {
    sqlx::query_scalar("SELECT id::text FROM departures WHERE action = 'withdraw'")
        .fetch_one(pool)
        .await
        .unwrap()
}

/// The requests were asked that many days ago, and their payments owed since then.
pub async fn days_pass(pool: &PgPool, days: i32) {
    for statement in [
        "UPDATE departures SET asked_at = asked_at - make_interval(days => $1)",
        "UPDATE payments_owed SET since = since - make_interval(days => $1)",
    ] {
        sqlx::query(statement).bind(days).execute(pool).await.unwrap();
    }
}

/// The next day, for the alerts: one a day for each request.
pub async fn next_day(pool: &PgPool) {
    sql(pool, "DELETE FROM alerts").await;
}

pub fn mails(api: &Api, subject: &str) -> Vec<Email> {
    let sent = api.mailer.sent.lock().unwrap();
    sent.iter().filter(|email| email.subject == subject).cloned().collect()
}

/// That many e-mails of that subject, once the server had the time to send them, and no more.
pub async fn sent(api: &Api, subject: &str, how_many: usize) -> Vec<Email> {
    until(subject, async || mails(api, subject).len() >= how_many).await;
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    let sent = mails(api, subject);
    assert_eq!(sent.len(), how_many, "{subject}");
    sent
}

/// Stripe tells us that a refund changed.
async fn refund_changed(api: &Api, kind: &str, payment: &str) {
    let object = json!({ "object": "refund", "id": "re_x", "payment_intent": payment });
    let event = json!({ "type": kind, "livemode": false, "data": { "object": object } });
    assert_eq!(send_event(api, event.to_string()).await, StatusCode::OK);
}

fn keys(api: &Api) -> Vec<String> {
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    let key = |asked: &super::stripe::Received| asked.headers["idempotency-key"].to_str().unwrap().to_owned();
    asked.iter().map(key).collect()
}

/// Le solde Stripe ne suffit pas : le remboursement attend. Rien ne dit qu'il est parti avant qu'il le soit.
#[sqlx::test]
async fn a_refund_that_waits_is_said_under_way(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refunds_wait(true);

    let done = withdraw(&api, &session).await;

    assert_eq!(done.status, StatusCode::OK, "{}", done.body);
    assert_eq!(
        (&done.body["refunded_cents"], &done.body["withdrawal"]["state"]),
        (&json!(899), &json!("pending"))
    );
    let receipt = &sent(&api, RECEIVED, 1).await[0];
    assert!(receipt.text.contains("est en cours"), "{}", receipt.text);
    assert!(!receipt.text.contains("est parti"), "{}", receipt.text);
    assert!(mails(&api, DONE).is_empty(), "nothing says it left");

    api.stripe.refund_leaves("re_1");
    every_night(&api.billing).await;
    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("Le remboursement est parti"), "{}", written.text);
    let shown = super::withdrawal::billing(&api, &session).await;
    assert_eq!(shown["withdrawal"]["state"], "sent", "read again at night: {shown}");
}

/// Parti, puis revenu : la carte était fermée. L'accès ne revient pas, Stripe réessaie une fois sous une autre clé, puis
/// c'est à nous : la demande reste en cours, montrée en cours, et nous le savons chaque jour.
#[sqlx::test]
async fn a_refund_that_fails_later_is_tried_again_once_and_told_to_us(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    let done = withdraw(&api, &session).await;
    assert_eq!(
        (&done.body["refunded_cents"], &done.body["withdrawal"]["state"]),
        (&json!(19_900), &json!("sent")),
        "{}",
        done.body
    );
    sent(&api, DONE, 1).await;

    api.stripe.refund_fails("re_1");
    every_night(&api.billing).await;

    assert_eq!(
        plan(&api, &session).await,
        "free",
        "renounced: the money is our debt, not their access"
    );
    assert_eq!(api.stripe.refunds_of("pi_cus_1").len(), 2, "tried again");
    let keys = keys(&api);
    assert_ne!(
        keys[0], keys[1],
        "under the first key, Stripe would answer the refund that failed"
    );
    assert_eq!(sent(&api, OWED, 1).await[0].to, "mathis@example.fr");
    sent(&api, DONE, 2).await;

    next_day(&pool).await;
    api.stripe.refund_fails("re_2");
    refund_changed(&api, "refund.failed", "pi_cus_1").await;
    sent(&api, OWED, 2).await;
    every_night(&api.billing).await;
    assert_eq!(
        api.stripe.refunds_of("pi_cus_1").len(),
        2,
        "twice is enough: the rest is ours"
    );

    let again = withdraw(&api, &session).await;
    assert_eq!(again.status, StatusCode::OK, "{}", again.body);
    assert_eq!(
        (
            &again.body["refunded_cents"],
            &again.body["withdrawal"]["state"],
            &again.body["withdrawal"]["cents"]
        ),
        (&json!(19_900), &json!("pending"), &json!(19_900)),
        "stuck, said under way, and nothing asked twice: {}",
        again.body
    );
    assert_eq!(plan(&api, &session).await, "free");
    let stuck =
        "SELECT count(*) FROM departures WHERE action = 'withdraw' AND done_at IS NULL AND ended_at IS NOT NULL";
    assert_eq!(count(&pool, stuck).await, 1);
    let failed = "SELECT count(*) FROM refunds WHERE status = 'failed'";
    assert_eq!(count(&pool, failed).await, 2);
    assert_eq!(api.stripe.refunds_of("pi_cus_1").len(), 2);
    sent(&api, DONE, 2).await;
    sent(&api, RECEIVED, 1).await;
    next_day(&pool).await;
    every_night(&api.billing).await;
    sent(&api, OWED, 3).await;
}

/// Ce que Stripe signale est relu aussitôt : le remboursement tombé est redemandé sans attendre la nuit.
#[sqlx::test]
async fn stripe_s_word_on_a_refund_is_read_at_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    withdraw(&api, &session).await;

    api.stripe.refund_fails("re_1");
    refund_changed(&api, "refund.failed", "pi_month").await;

    assert_eq!(api.stripe.refunds_of("pi_month").len(), 2);
    sent(&api, OWED, 1).await;
}

/// Demandé à temps, le dernier soir, et Stripe refuse ce jour-là : la demande tient. Elle est reçue, dite reçue, et la
/// nuit la finit, même des jours après.
#[sqlx::test]
async fn a_withdrawal_asked_in_time_is_never_forgotten(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);

    let asked = ask(&api, &session, "withdraw", Some(json!({ "reason": "too_expensive" }))).await;

    assert_eq!(asked.status, StatusCode::OK, "{}", asked.body);
    assert_eq!(
        (&asked.body["withdrawal"]["state"], &asked.body["refunded_cents"]),
        (&json!("pending"), &json!(899))
    );
    let shown = super::withdrawal::billing(&api, &session).await;
    assert_eq!(
        shown["withdrawal"]["state"], "pending",
        "the app shows it under way: {shown}"
    );
    let receipt = &sent(&api, RECEIVED, 1).await[0];
    assert!(
        receipt.text.contains("sans que vous ayez à la refaire"),
        "{}",
        receipt.text
    );
    sent(&api, OWED, 1).await;
    assert_eq!(
        api.stripe.subscription("sub_month")["status"],
        "canceled",
        "ended at the request, the money apart"
    );

    days_pass(&pool, 4).await;
    every_night(&api.billing).await;
    api.stripe
        .has_subscriptions(vec![subscription_begun("cus_1", "canceled", "month", days_ago(30))]);
    api.stripe.refuses_refunds(false);
    // Refusé pour de bon : plus rien n'est redemandé à Stripe sans nous (`support.sh retry`).
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("8,99\u{a0}€"), "{}", written.text);
    let counted =
        "SELECT sum(times)::bigint FROM leaving_reasons WHERE action = 'withdraw' AND reason = 'too_expensive'";
    assert_eq!(count(&pool, counted).await, 1, "the reason was kept with the request");
}

/// Stripe refuse pour de bon ; Mathis rend l'argent à la main, des jours après : la demande se termine, l'accusé part.
#[sqlx::test]
async fn a_refund_made_by_hand_settles_the_withdrawal(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    days_pass(&pool, 4).await;
    every_night(&api.billing).await;

    api.stripe.was_refunded("pi_month");
    every_night(&api.billing).await;

    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("8,99\u{a0}€"), "{}", written.text);
}

/// Demandé pendant une panne à 8,99 €, puis passé à l'année : ce qui est dit est ce qui est rendu.
#[sqlx::test]
async fn what_is_said_is_what_went_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.goes_down(true);
    withdraw(&api, &session).await;
    api.stripe.goes_down(false);
    let mut yearly = subscription_begun("cus_1", "active", "year", days_ago(1));
    yearly["id"] = json!("sub_month");
    yearly["latest_invoice"]["billing_reason"] = json!("subscription_update");
    api.stripe.has_subscriptions(vec![yearly]);
    api.stripe.has_invoice("sub_month", "pi_month", days_ago(10));

    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 899 + 8_499, "{}", done.body);
    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("93,98\u{a0}€"), "{}", written.text);
    assert!(written.text.contains("abonnement annuel"), "{}", written.text);
}

/// Payé deux fois, chaque achat a ses 14 jours : jusqu'à la fin du premier, les deux ensemble, et cette date-là.
#[sqlx::test]
async fn two_purchases_are_announced_together_until_the_first_closes(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription_begun("cus_1", "active", "month", days_ago(10))]);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;

    let billing = super::withdrawal::billing(&api, &session).await;

    assert_eq!(billing["refund_cents"], 899 + 19_900);
    let first: String = sqlx::query_scalar(
        "SELECT to_char((min(closes_at) - interval '1 second') AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS') FROM withdrawable",
    )
    .fetch_one(&pool)
    .await
    .unwrap();
    let until = billing["withdraw_until"].as_str().unwrap();
    assert!(until.starts_with(&first), "{until} is not the first to close, {first}");
}

/// Un compte supprimé n'efface pas une dette : le remboursement qui attend est encore suivi, et nous sommes prévenus.
#[sqlx::test]
async fn a_refund_is_followed_after_the_account_is_gone(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refunds_wait(true);
    withdraw(&api, &session).await;
    let deleted = api.call(Method::DELETE, "/v1/me", Some(&session), None).await;
    assert_eq!(deleted.status, StatusCode::NO_CONTENT);

    api.stripe.refund_fails("re_1");
    every_night(&api.billing).await;

    sent(&api, OWED, 1).await;
}

/// Deux refus le même jour, pour deux personnes : chacun nous parvient.
#[sqlx::test]
async fn each_refund_refused_reaches_us(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let camille = after_the_trial(&pool, &api).await;
    let dominique = api.sign_in("dominique@example.fr").await;
    sql(&pool, "UPDATE accounts SET trial_ends_at = now() - interval '1 day'").await;
    checkout(&api, &dominique, "year").await;
    let mut second = subscription("cus_2", "active", "month");
    second["id"] = json!("sub_two");
    second["latest_invoice"]["payments"]["data"][0]["payment"]["payment_intent"] = json!("pi_month_two");
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month"), second]);
    tell(&api, "cus_1").await;
    tell(&api, "cus_2").await;
    api.stripe.refuses_refunds(true);

    withdraw(&api, &camille).await;
    withdraw(&api, &dominique).await;

    sent(&api, OWED, 2).await;
}

/// La nuit ne peut pas finir une demande : nous le savons dès cette nuit-là, sans attendre la suivante.
#[sqlx::test]
async fn a_withdrawal_the_night_cannot_finish_is_told_to_us(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.goes_down(true);
    assert_eq!(withdraw(&api, &session).await.body["withdrawal"]["state"], "pending");

    every_night(&api.billing).await;

    let told = &sent(&api, OWED, 1).await[0];
    let id: String = sqlx::query_scalar("SELECT id::text FROM departures")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!(told.text.contains(&id), "{}", told.text);
}

/// La banque reprend le paiement entre la demande et la nuit : rien n'est rendu deux fois, et l'e-mail le dit.
#[sqlx::test]
async fn a_payment_the_bank_took_back_meanwhile_is_not_said_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_refunds(false);
    api.stripe.has_dispute("pi_month", "lost");

    every_night(&api.billing).await;

    assert!(api.stripe.refunds_of("pi_month").is_empty());
    let written = &sent(&api, DONE, 1).await[0];
    assert!(!written.text.contains("remboursés"), "{}", written.text);
    assert!(written.text.contains("repris par elle"), "{}", written.text);
}

/// Stripe refuse de l'arrêter à la demande, puis il s'arrête autrement : il n'est pas arrêté une seconde fois, ce que
/// Stripe refuserait, et la demande finit.
#[sqlx::test]
async fn a_subscription_over_meanwhile_is_not_cancelled_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_to_cancel(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_to_cancel(false);
    api.stripe
        .has_subscriptions(vec![super::stripe::subscription("cus_1", "canceled", "month")]);

    every_night(&api.billing).await;

    let cancels = api.stripe.received(Method::DELETE, "/v1/subscriptions/sub_month");
    assert_eq!(cancels.len(), 1, "asked once, at the request");
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let ended = "SELECT count(*) FROM departures WHERE done_at IS NOT NULL AND ended_at IS NOT NULL";
    assert_eq!(count(&pool, ended).await, 1);
    sent(&api, DONE, 1).await;
}

/// Le motif est compté au premier jour du mois, et ne reste pas à côté de la demande une fois compté.
#[sqlx::test]
async fn a_reason_is_counted_by_month_and_not_kept_with_the_request(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", Some(json!({ "reason": "too_expensive" }))).await;

    let by_month = "SELECT count(*) FROM leaving_reasons
                    WHERE day = date_trunc('month', now() AT TIME ZONE 'Europe/Paris')::date";
    assert_eq!(count(&pool, by_month).await, 1);
    let kept =
        "SELECT count(*) FROM information_schema.columns WHERE table_name = 'departures' AND column_name = 'reason'";
    assert_eq!(count(&pool, kept).await, 0, "never kept beside a request");
}

/// Notre solde ne suffit pas : Stripe garde le remboursement en attente jusqu'à 45 jours. Passé trois jours, nous le
/// savons chaque nuit, avec le numéro de la demande, bien avant le délai de la loi.
#[sqlx::test]
async fn a_refund_waiting_for_days_is_told_to_us(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refunds_wait(true);
    withdraw(&api, &session).await;
    every_night(&api.billing).await;
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    assert!(mails(&api, OWED).is_empty(), "a refund that waits a day is normal");

    days_pass(&pool, 4).await;
    every_night(&api.billing).await;

    let told = &sent(&api, OWED, 1).await[0];
    let id: String = sqlx::query_scalar("SELECT id::text FROM departures")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!(told.text.contains(&id), "{}", told.text);
    assert!(told.text.contains("support.sh settle"), "{}", told.text);
    assert!(!told.text.contains("camille"), "never an address: {}", told.text);
    every_night(&api.billing).await;
    sent(&api, OWED, 1).await;
    next_day(&pool).await;
    every_night(&api.billing).await;
    sent(&api, OWED, 2).await;
}

/// Un litige ouvert ne règle rien : la demande reste en cours, rien n'est remboursé deux fois, nous le savons. Gagné,
/// l'argent est de nouveau à rendre.
#[sqlx::test]
async fn an_open_dispute_keeps_the_request_open(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_refunds(false);
    // Celle du refus, écrite avant que le jour change.
    sent(&api, OWED, 1).await;
    next_day(&pool).await;
    api.stripe.has_dispute("pi_month", "needs_response");

    every_night(&api.billing).await;

    assert!(api.stripe.refunds_of("pi_month").is_empty(), "the bank has it for now");
    assert_eq!(billing_of(&api, &session).await["withdrawal"]["state"], "pending");
    let told = &sent(&api, OWED, 2).await[1];
    assert!(told.text.contains("conteste"), "{}", told.text);
    assert!(mails(&api, DONE).is_empty());

    api.stripe.has_dispute("pi_month", "won");
    every_night(&api.billing).await;
    // Refusé avant le litige : bloqué, et rien ne repart sans nous.
    assert_eq!(api.stripe.given_back("pi_month"), 0);
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("8,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
}

/// Une part rendue à la main après la demande ne règle que son montant : le reste est redemandé, pour son montant.
#[sqlx::test]
async fn a_part_given_back_by_hand_settles_only_its_amount(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_refunds(false);
    api.stripe
        .refunded_by_hand("pi_month", 300, time::OffsetDateTime::now_utc());

    every_night(&api.billing).await;
    assert_eq!(
        api.stripe.given_back("pi_month"),
        300,
        "refused once: asked no more by itself"
    );
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(asked.last().unwrap().field("amount"), Some("599"), "what is left, said");
    let given = "SELECT sum(cents)::bigint FROM refunds WHERE status = 'succeeded'";
    assert_eq!(count(&pool, given).await, 899, "300 by hand, 599 by us");
    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("8,99\u{a0}€"), "{}", written.text);
}

/// Revenu, et la charge de Stripe dit encore « tout remboursé » (ce que Stripe ne précise pas) : rien n'est dit parti,
/// la demande reste à régler, et nous le savons.
#[sqlx::test]
async fn a_refund_that_came_back_is_not_taken_as_given_from_the_charge(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.keeps_failed_refunds_counted();
    withdraw(&api, &session).await;
    sent(&api, DONE, 1).await;
    next_day(&pool).await;

    api.stripe.refund_fails("re_1");
    every_night(&api.billing).await;

    assert_eq!(billing_of(&api, &session).await["withdrawal"]["state"], "pending");
    assert_eq!(
        count(&pool, "SELECT count(*) FROM departures WHERE done_at IS NULL").await,
        1
    );
    sent(&api, OWED, 1).await;
    sent(&api, DONE, 1).await;
}

/// Rendu « pour rien » (un second abonnement à côté de l'accès à vie) : suivi comme les autres, et un échec nous parvient.
#[sqlx::test]
async fn a_payment_given_back_for_nothing_is_followed(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut bought = lifetime("cus_1", "paid", false);
    bought["created"] = json!(days_ago(30).unix_timestamp());
    api.stripe.has_pages(vec![bought]);
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    tell(&api, "cus_1").await;
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let owed = "SELECT count(*) FROM payments_owed WHERE payment = 'pi_month' AND departure_id IS NULL";
    assert_eq!(count(&pool, owed).await, 1, "kept until the money arrives");

    api.stripe.refund_fails("re_1");
    api.stripe.refuses_refunds(true);
    every_night(&api.billing).await;

    let told = &sent(&api, OWED, 1).await[0];
    assert!(told.text.contains("pi_month"), "{}", told.text);
    assert_eq!(api.stripe.refunds_of("pi_month").len(), 1);
    api.stripe.refuses_refunds(false);
    next_day(&pool).await;
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;
    assert_eq!(api.stripe.given_back("pi_month"), 899, "asked again under a new key");
    assert_eq!(
        keys(&api).iter().collect::<std::collections::HashSet<_>>().len(),
        keys(&api).len()
    );
}

/// L'e-mail n'est pas parti, puis le remboursement revient et Stripe refuse de le refaire : « reçue » part la nuit
/// suivante, jamais dite envoyée sans l'avoir été.
#[sqlx::test]
async fn a_receipt_is_never_said_sent_unless_it_was(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    api.mailer.down.store(true, std::sync::atomic::Ordering::Relaxed);
    withdraw(&api, &session).await;
    until("the e-mail was tried", async || {
        api.mailer.refused.load(std::sync::atomic::Ordering::Relaxed) > 0
    })
    .await;
    api.stripe.refund_fails("re_1");
    api.stripe.refuses_refunds(true);
    api.mailer.down.store(false, std::sync::atomic::Ordering::Relaxed);

    every_night(&api.billing).await;

    let receipt = &sent(&api, RECEIVED, 1).await[0];
    assert!(receipt.text.contains("en cours"), "{}", receipt.text);
    assert!(mails(&api, DONE).is_empty());
}

/// Le remboursement attendait ; Stripe dit qu'il est parti : « parti » part aussitôt, sans attendre la nuit.
#[sqlx::test]
async fn stripe_s_word_that_finishes_a_request_sends_its_acknowledgement(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refunds_wait(true);
    withdraw(&api, &session).await;
    sent(&api, RECEIVED, 1).await;

    api.stripe.refund_leaves("re_1");
    refund_changed(&api, "refund.updated", "pi_month").await;

    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("Le remboursement est parti"), "{}", written.text);
}

/// Deux paiements, le premier refusé : le second est remboursé quand même, et l'erreur nous parvient.
#[sqlx::test]
async fn an_error_on_one_payment_does_not_stop_the_others(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    api.stripe.refuses_refund_of(Some("pi_month"));

    let asked = withdraw(&api, &session).await;

    assert_eq!(asked.body["withdrawal"]["state"], "pending", "{}", asked.body);
    assert_eq!(api.stripe.refunds_of("pi_cus_1").len(), 1, "the other one went back");
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    sent(&api, OWED, 1).await;
}

/// Le motif est compté à la demande, même quand l'argent attend, et ce qui l'a compté ne se lit plus le lendemain.
#[sqlx::test]
async fn a_reason_is_counted_when_asked_and_tied_to_nobody(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refunds_wait(true);
    ask(&api, &session, "withdraw", Some(json!({ "reason": "little_use" }))).await;

    let counted = "SELECT sum(times)::bigint FROM leaving_reasons WHERE action = 'withdraw' AND reason = 'little_use'";
    assert_eq!(
        count(&pool, counted).await,
        1,
        "counted at the request, its money still waiting"
    );
    let version = "SELECT xmin::text::bigint FROM leaving_reasons";
    let before = count(&pool, version).await;
    every_night(&api.billing).await;
    assert_ne!(
        count(&pool, version).await,
        before,
        "the row's version no longer names the transaction of the request"
    );
}

async fn billing_of(api: &Api, session: &str) -> serde_json::Value {
    super::withdrawal::billing(api, session).await
}

/// L'e-mail « parti » part pendant qu'un remboursement revient : il n'est pas marqué comme si la demande était encore
/// réglée, et le « parti » de son règlement suivant part.
#[sqlx::test]
async fn a_parti_sent_while_the_money_came_back_does_not_swallow_the_next(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    api.mailer.hold(DONE);
    withdraw(&api, &session).await;
    sent(&api, RECEIVED, 1).await;
    until("« parti » is taken", async || {
        api.mailer.waiting.load(std::sync::atomic::Ordering::SeqCst) == 1
    })
    .await;
    api.stripe.refund_fails("re_1");
    api.stripe.refuses_refunds(true);
    every_night(&api.billing).await;
    api.mailer.let_go();
    sent(&api, DONE, 1).await;

    api.stripe.refuses_refunds(false);
    assert_eq!(retry_by_hand(&pool, "pi_cus_1").await, 1);
    every_night(&api.billing).await;

    sent(&api, DONE, 2).await;
}

/// La lecture du paiement à rendre pour rien échoue : rien n'est arrêté tant qu'il n'est pas écrit dû ; relu, il est
/// écrit, rendu, puis l'abonnement arrêté.
#[sqlx::test]
async fn a_payment_for_nothing_is_owed_before_its_subscription_ends(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut bought = lifetime("cus_1", "paid", false);
    bought["created"] = json!(days_ago(30).unix_timestamp());
    api.stripe.has_pages(vec![bought]);
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.stops_answering_for_payment_after(Some(("pi_month", 1)));

    tell(&api, "cus_1").await;

    assert_eq!(
        api.stripe.subscription("sub_month")["status"],
        "active",
        "not ended before it is owed"
    );
    api.stripe.stops_answering_for_payment_after(None);
    tell(&api, "cus_1").await;
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    let owed = "SELECT count(*) FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(count(&pool, owed).await, 1);
}

/// Une simple question de la banque (`warning_…`) ne retient rien : un remboursement entier y répond (Stripe).
#[sqlx::test]
async fn a_question_of_the_bank_does_not_hold_the_refund(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_refunds(false);
    api.stripe.has_dispute("pi_month", "warning_needs_response");
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);

    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
}

/// 8,99 € : 3 € rendus dans le tableau de bord, le nôtre refusé, 5,99 € réglés à la main ; puis les 3 € reviennent. Rien
/// n'est dit réglé : ils sont dus de nouveau, nous le savons, et « settle » ne propose qu'eux.
#[sqlx::test]
async fn a_payment_settled_by_hand_is_owed_again_when_stripe_s_part_comes_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    sent(&api, OWED, 1).await;
    api.stripe
        .refunded_by_hand("pi_month", 300, time::OffsetDateTime::now_utc());
    every_night(&api.billing).await;
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;
    let parti = &sent(&api, DONE, 1).await[0];
    assert!(
        parti.text.contains("3\u{a0}€ par le moyen de paiement"),
        "{}",
        parti.text
    );
    assert!(parti.text.contains("5,99\u{a0}€ par un autre moyen"), "{}", parti.text);
    next_day(&pool).await;

    api.stripe.refund_fails("re_1");
    refund_changed(&api, "refund.failed", "pi_month").await;
    every_night(&api.billing).await;

    assert_eq!(billing_of(&api, &session).await["withdrawal"]["state"], "pending");
    let owed = "SELECT left_cents FROM payments_owed_standing WHERE payment = 'pi_month' AND NOT is_settled";
    assert_eq!(count(&pool, owed).await, 300, "the 3 € are owed again");
    sent(&api, OWED, 2).await;
    sent(&api, DONE, 1).await;
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    let by_hand = "SELECT by_hand_cents FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(count(&pool, by_hand).await, 899, "3 € more, not all of it again");
    every_night(&api.billing).await;
    let parti = &sent(&api, DONE, 2).await[1];
    assert!(
        parti.text.contains("8,99\u{a0}€ vous sont remboursés"),
        "{}",
        parti.text
    );
    assert!(parti.text.contains("autre moyen"), "{}", parti.text);
}

/// Régler à la main n'est possible que pour un paiement bloqué : jamais tant qu'un remboursement a pu partir sans que nous
/// le sachions, ni tant qu'il attend.
#[sqlx::test]
async fn settling_by_hand_is_only_for_a_payment_that_is_blocked(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.loses_the_answer_of_the_next_refund();
    withdraw(&api, &session).await;
    assert_eq!(
        settle_by_hand(&pool, "pi_month").await,
        0,
        "Stripe made the refund and its answer was lost: nothing to settle twice"
    );
    every_night(&api.billing).await;
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 0, "given back meanwhile");
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    assert_eq!(
        count(&pool, "SELECT count(*) FROM payments_owed WHERE by_hand_at IS NOT NULL").await,
        0
    );
}

/// Stripe ne répond pas : rien ne dit que le remboursement est impossible, donc rien à régler à la main. Refusé pour de
/// bon : bloqué, à régler.
#[sqlx::test]
async fn a_payment_stripe_refuses_is_blocked_and_one_it_does_not_answer_for_is_not(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.goes_down(true);
    withdraw(&api, &session).await;
    every_night(&api.billing).await;
    assert_eq!(
        settle_by_hand(&pool, "pi_month").await,
        0,
        "Stripe is away: not blocked"
    );

    api.stripe.goes_down(false);
    api.stripe.refuses_refunds(true);
    every_night(&api.billing).await;
    assert_eq!(
        settle_by_hand(&pool, "pi_month").await,
        1,
        "refused for good: ours to settle"
    );
}

/// Un litige ouvert avant la demande ne ferme pas les 14 jours : la demande est écrite, retenue tant que la banque a
/// l'argent, et nous le savons. Perdu, la banque a rendu : rien n'est rendu une seconde fois.
#[sqlx::test]
async fn a_dispute_open_before_the_request_does_not_close_the_fourteen_days(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.has_dispute("pi_month", "needs_response");
    tell(&api, "cus_1").await;
    assert_eq!(billing_of(&api, &session).await["refund_cents"], 899);

    let asked = withdraw(&api, &session).await;

    assert_eq!(asked.status, StatusCode::OK, "{}", asked.body);
    assert_eq!(asked.body["withdrawal"]["state"], "pending", "{}", asked.body);
    assert!(api.stripe.refunds_of("pi_month").is_empty(), "the bank has it for now");
    let told = &sent(&api, OWED, 1).await[0];
    assert!(told.text.contains("conteste"), "{}", told.text);

    api.stripe.has_dispute("pi_month", "lost");
    every_night(&api.billing).await;
    assert!(api.stripe.refunds_of("pi_month").is_empty());
    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("repris par elle"), "{}", written.text);
    assert!(!written.text.contains("remboursés"), "{}", written.text);
}

/// Un litige perdu pour 3 € sur 8,99 € : la banque n'a repris que 3 €, les 5,99 € restants sont à rendre et rendus.
#[sqlx::test]
async fn a_dispute_lost_in_part_takes_back_only_its_amount(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.has_dispute_of("pi_month", "lost", 300);

    every_night(&api.billing).await;

    assert_eq!(billing_of(&api, &session).await["withdrawal"]["state"], "pending");
    assert_eq!(billing_of(&api, &session).await["withdrawal"]["cents"], 599);
    api.stripe.refuses_refunds(false);
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;
    assert_eq!(api.stripe.given_back("pi_month"), 599);
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(
        asked.last().unwrap().field("amount"),
        Some("599"),
        "what the bank left us to give, said"
    );
    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("5,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
    assert!(written.text.contains("repris par elle"), "{}", written.text);
    assert!(
        !written.text.contains("en entier"),
        "a part came from the bank: {}",
        written.text
    );
}

/// Brevo refuse un e-mail que la loi veut : nous le savons le jour même, il repart la nuit suivante.
#[sqlx::test]
async fn a_law_e_mail_that_does_not_leave_is_told_to_us(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.mailer.refuses(Some(RECEIVED));

    withdraw(&api, &session).await;

    let told = &sent(&api, "Souffle\u{a0}: un e-mail obligatoire n’est pas parti", 1).await[0];
    assert_eq!(told.to, "mathis@example.fr");
    assert!(!told.text.contains("camille"), "never an address: {}", told.text);
    api.mailer.refuses(None);
    every_night(&api.billing).await;
    sent(&api, RECEIVED, 1).await;
    sent(&api, DONE, 1).await;
}

/// L'argent est parti, mais Stripe refuse encore d'arrêter l'abonnement : « parti » ne promet pas qu'aucun paiement ne
/// sera plus prélevé.
#[sqlx::test]
async fn parti_does_not_promise_the_end_stripe_has_not_made(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_to_cancel(true);

    withdraw(&api, &session).await;

    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("8,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
    assert!(
        !written.text.contains("aucun paiement ne sera plus prélevé"),
        "{}",
        written.text
    );
    assert!(written.text.contains("il vous serait remboursé"), "{}", written.text);
}

/// Refusé par Stripe, donc à régler à la main ; puis la banque ouvre un litige. Plus rien ne se règle à la main, ni le
/// paiement ni la demande entière : la banque peut le rendre elle-même. L'alerte ne donne pas la commande.
#[sqlx::test]
async fn a_payment_the_bank_disputes_is_never_settled_by_hand(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    sent(&api, OWED, 1).await;
    api.stripe.refuses_refunds(false);
    api.stripe.has_dispute("pi_month", "needs_response");
    next_day(&pool).await;
    every_night(&api.billing).await;
    let id = request_id(&pool).await;

    assert_eq!(settle_by_hand(&pool, &id).await, 0, "the whole request");
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 0, "the payment alone");

    let told = &sent(&api, OWED, 2).await[1];
    assert!(told.text.contains("Ne payez rien à la main"), "{}", told.text);
    assert!(!told.text.contains(&format!("settle {id}")), "{}", told.text);
    let disputed = "SELECT count(*) FROM payments_owed_standing WHERE is_disputed AND NOT can_settle";
    assert_eq!(count(&pool, disputed).await, 1, "what « support.sh refunds » shows");
    api.stripe.has_dispute("pi_month", "lost");
    every_night(&api.billing).await;
    let written = &sent(&api, DONE, 1).await[0];
    assert!(written.text.contains("repris par elle"), "{}", written.text);
    assert!(
        !written.text.contains("autre moyen"),
        "paid once, by the bank: {}",
        written.text
    );
}

/// Demandé à temps pendant un litige ouvert, que nous gagnons le 25ᵉ jour : la demande a été écrite à son heure, et
/// l'argent repart sans que la personne ait à redemander, passé le délai.
#[sqlx::test]
async fn a_withdrawal_asked_under_a_dispute_is_given_back_once_the_bank_lets_go(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.has_dispute("pi_month", "needs_response");

    let asked = withdraw(&api, &session).await;

    assert_eq!(asked.status, StatusCode::OK, "{}", asked.body);
    sent(&api, RECEIVED, 1).await;
    assert_eq!(
        count(&pool, "SELECT count(*) FROM departures WHERE action = 'withdraw'").await,
        1
    );
    api.stripe
        .has_subscriptions(vec![subscription_begun("cus_1", "canceled", "month", days_ago(25))]);
    api.stripe.has_dispute("pi_month", "won");
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("8,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
}

/// Un accès à vie rendu par virement : trois ans après, la demande est oubliée, et l'accès ne revient pas.
#[sqlx::test]
async fn a_lifetime_purchase_settled_by_hand_stays_given_back_after_three_years(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    assert_eq!(settle_by_hand(&pool, "pi_cus_1").await, 1);
    every_night(&api.billing).await;
    sent(&api, DONE, 1).await;
    assert_eq!(plan(&api, &session).await, "free");

    api.stripe.has_pages(vec![super::stripe::lifetime_paid(
        "cus_1",
        "paid",
        false,
        days_ago(1200),
    )]);
    sql(&pool, "UPDATE departures SET done_at = done_at - interval '1200 days'").await;
    every_night(&api.billing).await;
    every_night(&api.billing).await;

    assert_eq!(
        count(&pool, "SELECT count(*) FROM departures").await,
        0,
        "forgotten after three years"
    );
    assert_eq!(
        plan(&api, &session).await,
        "free",
        "given back by transfer: nothing at Stripe says so"
    );
    let kept: Vec<serde_json::Value> =
        sqlx::query_scalar("SELECT to_jsonb(p) - 'settled_at' FROM payments_settled_by_hand p")
            .fetch_all(&pool)
            .await
            .unwrap();
    assert_eq!(
        kept,
        [json!({ "payment": "pi_cus_1" })],
        "what stays for good, and nothing more"
    );
}

/// Un second paiement à vie, pour rien, rendu par virement : trois ans après, il n'est pas remboursé par carte en plus.
#[sqlx::test]
async fn a_payment_for_nothing_settled_by_hand_is_not_given_back_again_after_three_years(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let first = super::stripe::lifetime_paid("cus_1", "paid", false, days_ago(1210));
    let mut second = super::stripe::lifetime_paid("cus_1", "paid", false, days_ago(1200));
    second["id"] = json!("cs_second");
    second["payment_intent"]["id"] = json!("pi_second");
    api.stripe.has_pages(vec![first, second]);
    api.stripe.refuses_refunds(true);
    tell(&api, "cus_1").await;
    assert_eq!(settle_by_hand(&pool, "pi_second").await, 1);
    api.stripe.refuses_refunds(false);
    every_night(&api.billing).await;
    assert!(api.stripe.refunds_of("pi_second").is_empty());

    sql(
        &pool,
        "UPDATE payments_owed SET created_at = created_at - interval '1200 days'",
    )
    .await;
    for _ in 0..3 {
        every_night(&api.billing).await;
    }

    assert_eq!(
        count(&pool, "SELECT count(*) FROM payments_owed").await,
        0,
        "forgotten after three years"
    );
    assert!(
        api.stripe.refunds_of("pi_second").is_empty(),
        "never by card on top of the transfer"
    );
}

/// Un litige ouvert sur un paiement rendu pour rien se sait dès que Stripe le dit, sans attendre la nuit : plus rien ne se
/// règle à la main.
#[sqlx::test]
async fn a_dispute_on_a_payment_for_nothing_is_known_at_stripe_s_word(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut second = lifetime("cus_1", "paid", false);
    second["id"] = json!("cs_second");
    second["payment_intent"]["id"] = json!("pi_second");
    api.stripe
        .has_pages(vec![lifetime("cus_1", "paid", false), second.clone()]);
    api.stripe.refuses_refunds(true);
    tell(&api, "cus_1").await;
    let blocked = "SELECT count(*) FROM payments_owed_standing WHERE payment = 'pi_second' AND can_settle";
    assert_eq!(count(&pool, blocked).await, 1, "refused: ours to settle");

    api.stripe.has_dispute("pi_second", "needs_response");
    api.stripe
        .has_pages(vec![lifetime("cus_1", "paid", false), super::stripe::disputed(second)]);
    refund_changed(&api, "charge.dispute.created", "pi_second").await;

    assert_eq!(settle_by_hand(&pool, "pi_second").await, 0);
}

/// Refusé par Stripe, donc « à régler à la main » : le virement peut partir à tout moment. Stripe accepte de nouveau, la
/// nuit passe, un événement arrive, la personne redemande : plus rien n'est demandé à Stripe sans nous.
#[sqlx::test]
async fn a_blocked_payment_is_never_asked_of_stripe_again_by_itself(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    let told = &sent(&api, OWED, 1).await[0];
    let settle = told.text.find("support.sh settle");
    let transfer = told.text.find("ensuite seulement le virement");
    assert!(
        settle.is_some() && settle < transfer,
        "settle first, then the transfer: {}",
        told.text
    );
    let asked = asked_of_stripe(&api);

    api.stripe.refuses_refunds(false);
    every_night(&api.billing).await;
    refund_changed(&api, "refund.updated", "pi_month").await;
    withdraw(&api, &session).await;
    next_day(&pool).await;
    every_night(&api.billing).await;

    assert_eq!(
        asked_of_stripe(&api),
        asked,
        "nothing asked of Stripe once it is ours to pay"
    );
    assert_eq!(api.stripe.given_back("pi_month"), 0);
    sent(&api, OWED, 2).await;
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    let by_hand = "SELECT by_hand_cents FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(count(&pool, by_hand).await, 899, "exactly what is left");
}

/// 3 € rendus dans le tableau de bord, le reste réglé à la main ; les 3 € reviennent et Stripe accepte de nouveau. Rien
/// de plus ne part par carte : ce qui reste se règle à la main, pour son montant.
async fn a_part_comes_back_after_the_rest_was_settled_by_hand(pool: PgPool, stays_counted: bool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    if stays_counted {
        api.stripe.keeps_failed_refunds_counted();
    }
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    sent(&api, OWED, 1).await;
    api.stripe
        .refunded_by_hand("pi_month", 300, time::OffsetDateTime::now_utc());
    every_night(&api.billing).await;
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;
    next_day(&pool).await;
    let asked = asked_of_stripe(&api);

    api.stripe.refuses_refunds(false);
    api.stripe.refund_fails("re_1");
    refund_changed(&api, "refund.failed", "pi_month").await;
    every_night(&api.billing).await;

    assert_eq!(
        asked_of_stripe(&api),
        asked,
        "a part was settled by hand: nothing more by card"
    );
    let by_card = "SELECT COALESCE(sum(cents), 0)::bigint FROM refunds WHERE status = 'succeeded'";
    assert_eq!(count(&pool, by_card).await, 0);
    sent(&api, OWED, 2).await;
    assert_eq!(
        retry_by_hand(&pool, "pi_month").await,
        0,
        "never the card after a transfer"
    );
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    let by_hand = "SELECT by_hand_cents FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(
        count(&pool, by_hand).await,
        899,
        "the 3 € more, and no more than what was paid"
    );
}

#[sqlx::test]
async fn after_a_part_settled_by_hand_nothing_more_leaves_by_card(pool: PgPool) {
    a_part_comes_back_after_the_rest_was_settled_by_hand(pool, false).await;
}

/// La même, quand Stripe laisse `amount_refunded` tel quel après l'échec.
#[sqlx::test]
async fn after_a_part_settled_by_hand_nothing_more_leaves_by_card_whatever_the_charge_says(pool: PgPool) {
    a_part_comes_back_after_the_rest_was_settled_by_hand(pool, true).await;
}

/// « retry » lève le blocage pour une demande de plus : une seule, de ce qui reste exactement, sous une clé qui dit le
/// montant.
#[sqlx::test]
async fn retry_asks_once_for_exactly_what_is_left(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe
        .refunded_by_hand("pi_month", 300, time::OffsetDateTime::now_utc());
    every_night(&api.billing).await;
    api.stripe.refuses_refunds(false);
    every_night(&api.billing).await;
    let asked = asked_of_stripe(&api);
    assert_eq!(api.stripe.given_back("pi_month"), 300, "blocked: nothing by itself");

    assert_eq!(retry_by_hand(&pool, &request_id(&pool).await).await, 1);
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 0, "lifted once");
    every_night(&api.billing).await;
    every_night(&api.billing).await;

    assert_eq!(asked_of_stripe(&api), asked + 1, "once");
    let last = api.stripe.received(Method::POST, "/v1/refunds").pop().unwrap();
    assert_eq!(last.field("amount"), Some("599"));
    let key = last.headers["idempotency-key"].to_str().unwrap();
    assert!(key.ends_with("-599"), "the key changes with the amount: {key}");
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    sent(&api, DONE, 1).await;
}

/// Après un « retry », un seul échec bloque de nouveau : une demande de plus, pas deux.
#[sqlx::test]
async fn after_a_retry_one_failure_blocks_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_refunds(false);
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;
    let asked = asked_of_stripe(&api);

    api.stripe.refund_fails("re_1");
    every_night(&api.billing).await;
    every_night(&api.billing).await;

    assert_eq!(asked_of_stripe(&api), asked);
    let blocked = "SELECT count(*) FROM payments_owed_standing WHERE can_settle AND left_cents = 899";
    assert_eq!(count(&pool, blocked).await, 1);
}

/// Bloqué, puis la banque ouvre un litige : plus de règlement à la main tant qu'il dure. Gagné : de nouveau à régler à la
/// main ou à relancer, et rien n'est parti tout seul.
#[sqlx::test]
async fn a_dispute_on_a_blocked_payment_forbids_settle_while_it_lasts(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    let can = "SELECT count(*) FROM payments_owed_standing WHERE can_settle";
    assert_eq!(count(&pool, can).await, 1);

    api.stripe.has_dispute("pi_month", "needs_response");
    refund_changed(&api, "charge.dispute.created", "pi_month").await;
    assert_eq!(count(&pool, can).await, 0);

    api.stripe.refuses_refunds(false);
    refund_changed(&api, "charge.dispute.updated", "pi_month").await;
    let held = "SELECT count(*) FROM payments_owed_standing WHERE is_disputed AND NOT can_retry";
    api.stripe.has_dispute("pi_month", "won");
    refund_changed(&api, "charge.dispute.closed", "pi_month").await;
    assert_eq!(
        api.stripe.given_back("pi_month"),
        0,
        "blocked before the dispute: not asked by itself"
    );
    assert_eq!(count(&pool, can).await, 1);
    api.stripe.has_dispute("pi_month", "needs_response");
    refund_changed(&api, "charge.dispute.created", "pi_month").await;
    assert_eq!(
        count(&pool, held).await,
        1,
        "nor asked of Stripe again while the bank holds it"
    );
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 0);
}

/// Deux « settle » en même temps : ce qui reste est compté une fois.
#[sqlx::test]
async fn two_settles_at_once_count_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    let mut first = pool.begin().await.unwrap();
    sqlx::query("SELECT * FROM settle_by_hand('pi_month', 'a', 'x')")
        .fetch_all(&mut *first)
        .await
        .unwrap();
    let other = pool.clone();
    let second = tokio::spawn(async move { settle_by_hand(&other, "pi_month").await });
    tokio::time::sleep(std::time::Duration::from_millis(300)).await;
    first.commit().await.unwrap();

    assert_eq!(second.await.unwrap(), 0, "the second one finds nothing left");
    let by_hand = "SELECT by_hand_cents FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(count(&pool, by_hand).await, 899);
}

/// Stripe refuse pour de bon de montrer un paiement (404) : rien n'en a été lu, donc rien n'est écrit, ni blocage ni
/// litige. Rien ne se règle à la main, l'alerte ne dit pas de le faire ; relu, il repart tout seul.
#[sqlx::test]
async fn a_payment_stripe_refuses_to_show_is_not_blocked_and_never_settled_by_hand(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.goes_down(true);
    withdraw(&api, &session).await;
    api.stripe.goes_down(false);
    api.stripe.hides_payment(Some("pi_month"));

    every_night(&api.billing).await;

    let blocked = "SELECT count(*) FROM payments_owed WHERE blocked_at IS NOT NULL";
    assert_eq!(count(&pool, blocked).await, 0, "nothing was read: nothing is written");
    assert_eq!(
        settle_by_hand(&pool, "pi_month").await,
        0,
        "the bank may hold it, a refund may have left: nobody knows"
    );
    let told = &sent(&api, OWED, 1).await[0];
    assert!(
        told.text.contains("Stripe refuse de montrer ce paiement"),
        "{}",
        told.text
    );
    assert!(!told.text.contains("Pour payer autrement"), "{}", told.text);

    api.stripe.hides_payment(None);
    every_night(&api.billing).await;
    assert_eq!(
        api.stripe.given_back("pi_month"),
        899,
        "read again, it leaves by itself"
    );
}

/// La banque tient le paiement avant la demande, et Stripe refuse de lister les remboursements : le litige est lu avec
/// le paiement, au premier tour, et rien ne se règle à la main.
#[sqlx::test]
async fn a_dispute_there_before_the_request_is_read_with_the_payment(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.has_dispute("pi_month", "needs_response");
    api.stripe.refuses_to_list_refunds(true);

    withdraw(&api, &session).await;

    assert_eq!(asked_of_stripe(&api), 0);
    let held = "SELECT count(*) FROM payments_owed_standing WHERE is_disputed AND NOT can_settle";
    assert_eq!(count(&pool, held).await, 1);
    assert_eq!(
        settle_by_hand(&pool, "pi_month").await,
        0,
        "the bank may give it back itself"
    );
}

/// Bloqué, puis contesté. Un tour qui n'a pas pu lire le paiement chez Stripe (Stripe absent, le paiement sans réponse,
/// le paiement refusé pour de bon) ne lève pas le litige : rien ne se règle à la main tant que la banque le tient.
#[sqlx::test]
async fn a_turn_that_read_nothing_at_stripe_does_not_lift_the_dispute(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.has_dispute("pi_month", "needs_response");
    refund_changed(&api, "charge.dispute.created", "pi_month").await;
    let held = "SELECT count(*) FROM payments_owed_standing WHERE is_disputed AND NOT can_settle AND NOT can_retry";
    assert_eq!(count(&pool, held).await, 1, "held by the bank");

    api.stripe.goes_down(true);
    every_night(&api.billing).await;
    api.stripe.goes_down(false);
    assert_eq!(count(&pool, held).await, 1, "Stripe was away: nothing was read");
    api.stripe.stops_answering_for_payment_after(Some(("pi_month", 0)));
    every_night(&api.billing).await;
    api.stripe.stops_answering_for_payment_after(None);
    assert_eq!(count(&pool, held).await, 1, "the payment was not read");
    api.stripe.hides_payment(Some("pi_month"));
    every_night(&api.billing).await;
    api.stripe.hides_payment(None);
    assert_eq!(
        count(&pool, held).await,
        1,
        "Stripe refused to show it: blocked it stays, disputed too"
    );

    assert_eq!(
        settle_by_hand(&pool, "pi_month").await,
        0,
        "the bank may give it back itself"
    );
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 0);
    api.stripe.has_dispute("pi_month", "won");
    every_night(&api.billing).await;
    assert_eq!(count(&pool, held).await, 0, "read, and the bank let go");
}

/// 3 € rendus dans le tableau de bord trente secondes avant la demande : ils ne comptent pas comme rendus par nous. Le
/// reste part en entier, et ce qui est dit est ce qui est parti.
#[sqlx::test]
async fn a_part_given_back_just_before_the_request_is_not_counted_as_ours(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let before = time::OffsetDateTime::now_utc() - time::Duration::seconds(30);
    api.stripe.refunded_by_hand("pi_month", 300, before);

    let done = withdraw(&api, &session).await;
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899, "all that was paid went back");
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    let amounts: Vec<Option<&str>> = asked.iter().map(|asked| asked.field("amount")).collect();
    assert_eq!(amounts, [Some("599")]);
    assert_eq!(done.body["refunded_cents"], 599, "{}", done.body);
    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("5,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
}

/// Renoncé, et Stripe n'arrête pas l'abonnement : il se renouvelle, et une part de ce renouvellement est rendue dans le
/// tableau de bord avant la nuit. Le reste est rendu en entier.
#[sqlx::test]
async fn a_part_of_a_renewal_given_back_before_the_night_is_not_counted_as_ours(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_to_cancel(true);
    withdraw(&api, &session).await;
    days_pass(&pool, 1).await;
    let now = time::OffsetDateTime::now_utc();
    api.stripe
        .has_invoice("sub_month", "pi_month_2", now - time::Duration::hours(3));
    api.stripe
        .refunded_by_hand("pi_month_2", 300, now - time::Duration::hours(1));

    every_night(&api.billing).await;
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month_2"), 899);
    let unsettled = "SELECT count(*) FROM payments_owed_standing WHERE NOT is_settled";
    assert_eq!(count(&pool, unsettled).await, 0);
}

/// Un second paiement à vie, pour rien, dont une part a été rendue à la main juste avant que nous le voyions : le reste
/// est rendu en entier.
#[sqlx::test]
async fn a_part_of_a_payment_for_nothing_given_back_before_we_saw_it_is_not_counted_as_ours(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut second = lifetime("cus_1", "paid", false);
    second["id"] = json!("cs_second");
    second["payment_intent"]["id"] = json!("pi_second");
    second["payment_intent"]["latest_charge"]["amount_refunded"] = json!(5_000);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false), second]);
    api.stripe
        .refunded_by_hand("pi_second", 5_000, time::OffsetDateTime::now_utc());

    tell(&api, "cus_1").await;

    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(
        asked.last().unwrap().field("amount"),
        Some("14900"),
        "what Stripe still has of it"
    );
    let unsettled = "SELECT count(*) FROM payments_owed_standing WHERE NOT is_settled";
    assert_eq!(count(&pool, unsettled).await, 0);
}

/// Une nuit sans réponse de Stripe pour un paiement déjà bloqué : l'alerte ne dit pas que « settle » le refuse.
#[sqlx::test]
async fn a_night_without_an_answer_does_not_say_what_settle_refuses(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    sent(&api, OWED, 1).await;
    next_day(&pool).await;

    api.stripe.goes_down(true);
    every_night(&api.billing).await;

    let told = &sent(&api, OWED, 2).await[1];
    assert!(told.text.contains("Stripe n’a pas répondu"), "{}", told.text);
    assert!(
        !told.text.contains("le refuse jusque-là"),
        "it is blocked: settle takes it: {}",
        told.text
    );
    assert!(told.text.contains("support.sh refunds"), "{}", told.text);
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
}

/// Le début d'une seconde : ce qui suit tient dans la même, et aucune horloge ne le départage.
async fn start_of_a_second() {
    while time::OffsetDateTime::now_utc().millisecond() >= 40 {
        tokio::time::sleep(std::time::Duration::from_millis(5)).await;
    }
}

/// 3 € rendus dans le tableau de bord 200 ms avant la demande, dans la même seconde, et la liste des remboursements sans
/// réponse à ce moment. Ce qui reste dû et ce qui en était déjà parti viennent d'une seule réponse de Stripe : la liste
/// n'est pas demandée à part, et le reste part en entier, sous notre nom.
#[sqlx::test]
async fn what_is_owed_and_what_was_given_back_before_come_from_one_answer(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    start_of_a_second().await;
    api.stripe
        .refunded_by_hand("pi_month", 300, time::OffsetDateTime::now_utc());
    tokio::time::sleep(std::time::Duration::from_millis(200)).await;
    api.stripe.leaves_refund_lists_unanswered(1);

    let done = withdraw(&api, &session).await;
    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899, "all that was paid went back");
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    let amounts: Vec<Option<&str>> = asked.iter().map(|asked| asked.field("amount")).collect();
    assert_eq!(amounts, [Some("599")]);
    assert_eq!(
        asked[0].field("metadata[souffle_owed]"),
        Some("pi_month"),
        "ours, by name"
    );
    assert_eq!(done.body["refunded_cents"], 599, "{}", done.body);
    let apart = api.stripe.received(Method::GET, "/v1/refunds");
    assert!(apart.is_empty(), "the refunds come with the payment, never asked apart");
    assert_eq!(mails(&api, OWED).len(), 0);
}

/// Stripe absent à la demande, et 3 € rendus dans le tableau de bord dix minutes avant, jamais relus : ce qui est dû
/// vient de la dernière lecture, ce qui est parti depuis en est retiré une fois. Rien n'est bloqué, aucun virement n'est
/// demandé pour ce que la personne a déjà reçu.
#[sqlx::test]
async fn a_part_given_back_and_never_read_before_a_request_made_without_stripe_counts_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let before = time::OffsetDateTime::now_utc() - time::Duration::minutes(10);
    api.stripe.refunded_by_hand("pi_month", 300, before);
    api.stripe.goes_down(true);
    withdraw(&api, &session).await;
    api.stripe.goes_down(false);

    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(asked.last().unwrap().field("amount"), Some("599"));
    let unsettled = "SELECT count(*) FROM payments_owed_standing WHERE NOT is_settled";
    assert_eq!(count(&pool, unsettled).await, 0);
    let blocked = "SELECT count(*) FROM payments_owed WHERE blocked_at IS NOT NULL";
    assert_eq!(count(&pool, blocked).await, 0);
    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("8,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
    assert_eq!(mails(&api, OWED).len(), 0, "no transfer is asked for what was received");
}

/// Un paiement dont on ne sait pas ce que Stripe en avait rendu avant (écrit avant que ce soit gardé) : tout ce qui a
/// été payé est dû, et tout ce que Stripe en a rendu compte, le nôtre même quand sa réponse s'est perdue. Rien n'est
/// bloqué, et aucun virement n'est demandé pour ce que la personne a reçu.
#[sqlx::test]
async fn a_payment_whose_refunds_of_before_are_not_known_counts_all_that_stripe_gave_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    sql(&pool, "UPDATE withdrawable SET refunds_before = NULL").await;
    let before = time::OffsetDateTime::now_utc() - time::Duration::minutes(10);
    api.stripe.refunded_by_hand("pi_month", 300, before);
    api.stripe.goes_down(true);
    withdraw(&api, &session).await;
    api.stripe.goes_down(false);

    api.stripe.loses_the_answer_of_the_next_refund();
    every_night(&api.billing).await;
    next_day(&pool).await;
    every_night(&api.billing).await;

    assert_eq!(
        asked_of_stripe(&api),
        1,
        "ours is read with the payment: never asked twice"
    );
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let unsettled = "SELECT count(*) FROM payments_owed_standing WHERE NOT is_settled";
    assert_eq!(count(&pool, unsettled).await, 0);
    let blocked = "SELECT count(*) FROM payments_owed WHERE blocked_at IS NOT NULL";
    assert_eq!(count(&pool, blocked).await, 0, "Stripe has nothing left of it");
    let told = mails(&api, OWED);
    assert!(
        told.iter().all(|told| !told.text.contains("pour payer autrement")),
        "the lost answer is told, no transfer is asked for what was received"
    );
}

/// Bloqué : avant tout virement, l'alerte fait regarder chez Stripe ce qui a déjà été rendu en tout, et ne promet pas
/// qu'un remboursement du tableau de bord sera reconnu.
#[sqlx::test]
async fn a_blocked_payment_is_told_to_be_checked_at_stripe_before_any_transfer(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);

    withdraw(&api, &session).await;

    let told = &sent(&api, OWED, 1).await[0].text;
    let check = told.find("ce qui a déjà été rendu").expect(told);
    let settle = told.find("support.sh settle").expect(told);
    assert!(check < settle, "{told}");
    assert!(told.contains("ne virez rien"), "{told}");
    assert!(told.contains("sans compter ceux qui ont échoué"), "{told}");
    assert!(!told.contains("est reconnu la nuit suivante"), "{told}");
}

/// Un second abonnement payé pour rien, et Stripe refuse de lister les remboursements : il est rendu et arrêté quand
/// même, la liste n'y est pour rien.
#[sqlx::test]
async fn a_second_subscription_is_stopped_whatever_the_list_of_refunds_says(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut bought = lifetime("cus_1", "paid", false);
    bought["created"] = json!(days_ago(30).unix_timestamp());
    api.stripe.has_pages(vec![bought]);
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.refuses_to_list_refunds(true);

    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
}

/// Plus de remboursements que Stripe n'en dit avec le paiement : le reste est lu dans leur liste, et tous comptent.
#[sqlx::test]
async fn refunds_stripe_does_not_say_with_the_payment_are_read_from_their_list(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe.refuses_refunds(false);
    api.stripe.says_few_refunds_with_a_payment(1);
    let now = time::OffsetDateTime::now_utc();
    api.stripe.refunded_by_hand("pi_month", 300, now);
    api.stripe.refunded_by_hand("pi_month", 200, now);

    every_night(&api.billing).await;

    let given = "SELECT COALESCE(sum(cents), 0)::bigint FROM refunds WHERE status = 'succeeded'";
    assert_eq!(
        count(&pool, given).await,
        500,
        "both, though one only came with the payment"
    );
    assert_eq!(retry_by_hand(&pool, "pi_month").await, 1);
    every_night(&api.billing).await;
    assert_eq!(api.stripe.given_back("pi_month"), 899);
}

/// 3 € rendus dans le tableau de bord avant la demande, les 5,99 € restants par nous ; puis le remboursement d'avant
/// échoue (carte fermée). Tout ce qui a été payé est dû : ses 3 € sont redemandés, nous le savons, et « parti » redit
/// ce qui est vraiment parti.
#[sqlx::test]
async fn a_refund_made_before_the_request_that_fails_later_is_owed_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);
    let done = withdraw(&api, &session).await;
    assert_eq!(done.body["refunded_cents"], 599, "{}", done.body);
    let first = &sent(&api, DONE, 1).await[0];
    assert!(
        first.text.contains("5,99\u{a0}€ vous sont remboursés"),
        "{}",
        first.text
    );

    api.stripe.refund_fails("re_1");
    refund_changed(&api, "refund.failed", "pi_month").await;

    assert_eq!(
        api.stripe.given_back("pi_month"),
        899,
        "the 3 € that came back are asked again"
    );
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    let amounts: Vec<Option<&str>> = asked.iter().map(|asked| asked.field("amount")).collect();
    assert_eq!(amounts, [Some("599"), Some("300")]);
    let told = &sent(&api, OWED, 1).await[0];
    assert!(told.text.contains("est revenu"), "{}", told.text);
    let again = &sent(&api, DONE, 2).await[1];
    assert!(
        again.text.contains("8,99\u{a0}€ vous sont remboursés"),
        "{}",
        again.text
    );
}

/// La même chose pour un paiement bloqué : ce que « settle » affiche est tout ce qui a été payé, rien n'est arrivé.
#[sqlx::test]
async fn a_refund_made_before_the_request_that_fails_on_a_blocked_payment_is_to_settle_too(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    let left = "SELECT left_cents FROM payments_owed_standing WHERE can_settle";
    assert_eq!(count(&pool, left).await, 599, "3 € are at Stripe's, held");

    api.stripe.refund_fails("re_1");
    refund_changed(&api, "refund.failed", "pi_month").await;

    assert_eq!(count(&pool, left).await, 899);
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    let by_hand = "SELECT by_hand_cents FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(count(&pool, by_hand).await, 899, "all that was paid is to transfer");
}

/// La carte est fermée : le remboursement d'avant et les nôtres échouent tous. Deux échecs bloquent, et « settle »
/// affiche tout ce qui a été payé.
#[sqlx::test]
async fn every_refund_of_a_closed_card_comes_back_and_all_that_was_paid_is_to_settle(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);
    withdraw(&api, &session).await;
    for refund in ["re_2", "re_1", "re_3"] {
        api.stripe.refund_fails(refund);
        refund_changed(&api, "refund.failed", "pi_month").await;
    }

    assert_eq!(api.stripe.given_back("pi_month"), 0, "nothing reached the person");
    assert_eq!(asked_of_stripe(&api), 2, "two failures: asked no more");
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    let by_hand = "SELECT by_hand_cents FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(count(&pool, by_hand).await, 899);
}

/// 3 € rendus dans le tableau de bord avant la demande, qui attendent encore (notre solde ne suffit pas) : le reste
/// part aussitôt, sans les attendre, et la demande est faite. Ils échouent ensuite : ils sont dus à leur tour.
#[sqlx::test]
async fn a_refund_made_before_the_request_that_waits_holds_nothing_and_is_owed_once_it_fails(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);
    api.stripe.refund_waits("re_1");

    let done = withdraw(&api, &session).await;

    assert_eq!(done.body["refunded_cents"], 599, "{}", done.body);
    assert_eq!(done.body["withdrawal"]["state"], "sent", "{}", done.body);
    assert_eq!(asked_of_stripe(&api), 1);
    let waiting = "SELECT before_cents FROM payments_owed_standing WHERE is_settled AND NOT waits";
    assert_eq!(count(&pool, waiting).await, 300);

    api.stripe.refund_fails("re_1");
    refund_changed(&api, "refund.failed", "pi_month").await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(asked.last().unwrap().field("amount"), Some("300"));
}

/// 3 € rendus avant la demande attendent toujours : la demande est faite, mais la personne n'a pas tout reçu. Nous le
/// savons au bout de trois jours, chaque jour, et plus rien n'est dit une fois l'argent parti.
#[sqlx::test]
async fn a_refund_made_before_the_request_that_waits_too_long_is_told(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);
    api.stripe.refund_waits("re_1");
    let done = withdraw(&api, &session).await;
    assert_eq!(done.body["withdrawal"]["state"], "sent", "{}", done.body);

    every_night(&api.billing).await;
    assert!(mails(&api, OWED).is_empty(), "a refund that waits a day is normal");

    sql(&pool, "UPDATE refunds SET created_at = created_at - interval '4 days'").await;
    every_night(&api.billing).await;
    let told = &sent(&api, OWED, 1).await[0];
    assert!(told.text.contains("pi_month"), "{}", told.text);
    assert!(told.text.contains("attend depuis plus de 3"), "{}", told.text);
    assert_eq!(api.stripe.given_back("pi_month"), 899, "nothing more is asked");

    sql(&pool, "UPDATE alerts SET day = day - 1").await;
    api.stripe.refund_leaves("re_1");
    every_night(&api.billing).await;
    assert_eq!(mails(&api, OWED).len(), 1);
}

/// Un remboursement qui avait déjà échoué avant la demande n'est pas une nouvelle : tout part, et rien n'est dit.
#[sqlx::test]
async fn a_refund_that_had_failed_before_the_request_is_no_news(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);
    api.stripe.refund_fails("re_1");

    let done = withdraw(&api, &session).await;
    every_night(&api.billing).await;

    assert_eq!(done.body["refunded_cents"], 899, "{}", done.body);
    assert_eq!(api.stripe.given_back("pi_month"), 899);
    assert_eq!(asked_of_stripe(&api), 1);
    assert!(mails(&api, OWED).is_empty());
}

/// 3 € rendus avant la dernière lecture, puis une demande faite sans Stripe : ce que la demande doit et ce qui était
/// déjà parti viennent de cette lecture (`withdrawable.refunds_before`). Ce qui est dit est ce que la demande rend, pas
/// ce que le tableau de bord avait rendu avant elle.
#[sqlx::test]
async fn a_request_made_without_stripe_says_what_it_gives_back_itself(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.was_refunded_in_part("pi_month", 300);
    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);
    api.stripe.goes_down(true);
    let done = withdraw(&api, &session).await;
    api.stripe.goes_down(false);
    assert_eq!(done.body["refunded_cents"], 599, "{}", done.body);
    let before: Vec<String> = sqlx::query_scalar("SELECT refunds_before FROM payments_owed")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(before, ["re_1"]);

    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    let amounts: Vec<Option<&str>> = asked.iter().map(|asked| asked.field("amount")).collect();
    assert_eq!(amounts, [Some("599")]);
    assert_eq!(mails(&api, OWED).len(), 0);
    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("5,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
}

/// Bloqué, puis Stripe refuse de montrer le paiement : l'alerte ne dit pas que « settle » le refuse, il l'accepte
/// encore ; elle fait regarder le paiement chez Stripe d'abord, et n'accuse pas la clé (un 401 ou un 403 n'arrive
/// jamais là).
#[sqlx::test]
async fn a_blocked_payment_stripe_then_hides_is_not_said_refused_by_settle(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    sent(&api, OWED, 1).await;
    api.stripe.hides_payment(Some("pi_month"));
    next_day(&pool).await;

    every_night(&api.billing).await;

    let told = &sent(&api, OWED, 2).await[1].text;
    assert!(told.contains("Stripe refuse de montrer ce paiement"), "{told}");
    assert!(!told.contains("ne laisse rien régler à la main"), "{told}");
    assert!(!told.contains("la clé"), "{told}");
    assert!(told.contains("tableau de bord de Stripe"), "{told}");
    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
}

/// Bloqué, puis 3 € rendus dans le tableau de bord : ils comptent dès que Stripe le dit, et « settle » affiche le
/// reste.
#[sqlx::test]
async fn a_dashboard_refund_of_a_blocked_payment_counts_from_stripe_s_word(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_refunds(true);
    withdraw(&api, &session).await;
    api.stripe
        .refunded_by_hand("pi_month", 300, time::OffsetDateTime::now_utc());

    refund_changed(&api, "charge.refunded", "pi_month").await;

    assert_eq!(settle_by_hand(&pool, "pi_month").await, 1);
    let by_hand = "SELECT by_hand_cents FROM payments_owed WHERE payment = 'pi_month'";
    assert_eq!(count(&pool, by_hand).await, 599);
}

/// Un second abonnement payé pour rien, dont Stripe a plus de remboursements qu'il n'en dit avec le paiement : leur
/// liste est lue, le reste est rendu et l'abonnement arrêté.
#[sqlx::test]
async fn a_second_subscription_with_more_refunds_than_stripe_says_at_once_is_given_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut bought = lifetime("cus_1", "paid", false);
    bought["created"] = json!(days_ago(30).unix_timestamp());
    api.stripe.has_pages(vec![bought]);
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.says_few_refunds_with_a_payment(1);
    api.stripe.was_refunded_in_part("pi_month", 100);
    api.stripe.was_refunded_in_part("pi_month", 100);

    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(asked.last().unwrap().field("amount"), Some("699"));
    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    let unsettled = "SELECT count(*) FROM payments_owed_standing WHERE NOT is_settled";
    assert_eq!(count(&pool, unsettled).await, 0);
}

/// Le même, et Stripe refuse leur liste : le paiement n'a pas pu être lu, rien n'en est écrit, et l'abonnement n'est
/// pas arrêté sans que son paiement soit dû. Stripe redit l'événement.
#[sqlx::test]
async fn a_second_subscription_whose_refunds_cannot_be_listed_is_not_stopped_unowed(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut bought = lifetime("cus_1", "paid", false);
    bought["created"] = json!(days_ago(30).unix_timestamp());
    api.stripe.has_pages(vec![bought]);
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.says_few_refunds_with_a_payment(1);
    api.stripe.was_refunded_in_part("pi_month", 100);
    api.stripe.was_refunded_in_part("pi_month", 100);
    api.stripe.refuses_to_list_refunds(true);

    let told = tell(&api, "cus_1").await;

    assert_ne!(told, StatusCode::OK, "Stripe says the event again");
    assert_eq!(count(&pool, "SELECT count(*) FROM payments_owed").await, 0);
    assert_eq!(
        api.stripe.subscription("sub_month")["status"],
        "active",
        "never stopped while nothing says its payment is owed"
    );
    assert_eq!(asked_of_stripe(&api), 0);
}
