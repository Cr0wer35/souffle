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

/// What `deploy/support.sh settle` writes: paid back outside Stripe, what is left of the payment.
pub async fn settle_by_hand(pool: &PgPool, payment: &str) {
    sqlx::query(
        "UPDATE payments_owed o SET by_hand_cents = o.cents - s.given_cents, by_hand_at = now(),
             by_hand_note = 'virement', by_hand_by = 'test'
         FROM payments_owed_standing s
         WHERE s.payment = o.payment AND NOT s.is_settled AND NOT s.waits AND o.payment = $1",
    )
    .bind(payment)
    .execute(pool)
    .await
    .unwrap();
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

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let written = &sent(&api, DONE, 1).await[0];
    assert!(
        written.text.contains("8,99\u{a0}€ vous sont remboursés"),
        "{}",
        written.text
    );
}

/// Une part rendue à la main après la demande ne règle que son montant : le reste est redemandé, sans montant.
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

    assert_eq!(api.stripe.given_back("pi_month"), 899);
    let asked = api.stripe.received(Method::POST, "/v1/refunds");
    assert_eq!(asked.last().unwrap().field("amount"), None);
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

    every_night(&api.billing).await;

    assert_eq!(api.stripe.given_back("pi_month"), 899);
}
