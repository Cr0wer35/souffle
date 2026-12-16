//! What is written to somebody who leaves: once, with its date, and again the next night when the e-mail did not go.

use std::sync::atomic::Ordering;

use sqlx::PgPool;

use super::billing::{after_the_trial, tell};
use super::stopping::{ask, subscriber};
use super::stripe::{lifetime, subscription};
use super::{Api, count, sql, until};
use crate::billing::every_night;
use crate::email::Email;

const OWED: &str = "SELECT count(*) FROM departures WHERE mailed_at IS NULL AND undone_at IS NULL";

/// What was sent about leaving, after the server had the time to send it.
async fn written(api: &Api, pool: &PgPool) -> Vec<Email> {
    until("the e-mail leaves", async || count(pool, OWED).await == 0).await;
    tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    let sent = api.mailer.sent.lock().unwrap();
    sent.iter()
        .filter(|email| email.subject.contains("enregistrée"))
        .cloned()
        .collect()
}

#[sqlx::test]
async fn a_stop_is_acknowledged_once_with_its_dates(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    for _ in 0..2 {
        ask(&api, &session, "stop", None).await;
    }

    let sent = written(&api, &pool).await;

    assert_eq!(sent.len(), 1, "asked twice, written once");
    assert_eq!(sent[0].to, "camille@example.fr");
    assert_eq!(sent[0].subject, "Votre résiliation est enregistrée");
    let in_paris = "SELECT to_char(asked_at AT TIME ZONE 'Europe/Paris', 'FMDD|YYYY \"à\" HH24:MI') || '#' ||
                    to_char(ends_at AT TIME ZONE 'Europe/Paris', 'FMDD|YYYY \"à\" HH24:MI') FROM departures";
    let dates: String = sqlx::query_scalar(in_paris).fetch_one(&pool).await.unwrap();
    for date in dates.split('#') {
        let (_, year_and_time) = date.split_once('|').unwrap();
        assert!(sent[0].text.contains(year_and_time), "{date} not in {}", sent[0].text);
    }
    assert!(
        sent[0]
            .text
            .contains("Votre abonnement mensuel (8,99\u{a0}€) s’arrête le ")
    );

    // Repris, puis arrêté de nouveau : une nouvelle demande, un nouvel accusé.
    ask(&api, &session, "resume", None).await;
    ask(&api, &session, "stop", None).await;
    assert_eq!(written(&api, &pool).await.len(), 2);
}

#[sqlx::test]
async fn a_withdrawal_is_acknowledged_with_what_goes_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    for _ in 0..2 {
        ask(&api, &session, "withdraw", None).await;
    }

    let sent = written(&api, &pool).await;

    assert_eq!(sent.len(), 1);
    assert_eq!(sent[0].subject, "Votre rétractation est enregistrée");
    assert!(
        sent[0].text.contains("207,99\u{a0}€ vous sont remboursés"),
        "{}",
        sent[0].text
    );
    for what in ["à votre abonnement mensuel", "à votre accès à vie"] {
        assert!(sent[0].text.contains(what), "{}", sent[0].text);
    }
}

#[sqlx::test]
async fn an_e_mail_that_does_not_leave_undoes_nothing_and_goes_the_next_night(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.mailer.down.store(true, Ordering::Relaxed);

    let stopped = ask(&api, &session, "stop", None).await;
    assert_eq!(stopped.body["subscription"]["state"], "ending");
    // L'accusé, puis l'alerte qui le dit : refusés tous les deux, la messagerie est en panne.
    until("it was tried", async || api.mailer.refused.load(Ordering::Relaxed) >= 1).await;
    until("it is owed again", async || count(&pool, OWED).await == 1).await;
    api.mailer.down.store(false, Ordering::Relaxed);

    every_night(&api.billing).await;
    every_night(&api.billing).await;

    assert_eq!(written(&api, &pool).await.len(), 1);
}

#[sqlx::test]
async fn nothing_is_written_of_a_stop_taken_back_nor_of_an_unfinished_withdrawal(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.mailer.down.store(true, Ordering::Relaxed);
    ask(&api, &session, "stop", None).await;
    // L'accusé, puis l'alerte qui le dit : refusés tous les deux, la messagerie est en panne.
    until("it was tried", async || api.mailer.refused.load(Ordering::Relaxed) >= 1).await;
    ask(&api, &session, "resume", None).await;
    api.mailer.down.store(false, Ordering::Relaxed);
    api.stripe.refuses_refunds(true);
    ask(&api, &session, "withdraw", None).await;

    every_night(&api.billing).await;

    let sent = api.mailer.sent.lock().unwrap();
    assert!(!sent.iter().any(|email| email.subject.contains("enregistrée")));
}

/// Trois ans, décidé par Mathis le 15 décembre 2026.
#[sqlx::test]
async fn what_was_asked_is_forgotten_after_three_years(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", None).await;
    written(&api, &pool).await;
    sql(
        &pool,
        "UPDATE departures SET done_at = now() - interval '3 years' + interval '1 day'",
    )
    .await;
    every_night(&api.billing).await;
    assert_eq!(count(&pool, "SELECT count(*) FROM departures").await, 1);
    sql(
        &pool,
        "UPDATE departures SET done_at = now() - interval '3 years' - interval '1 day'",
    )
    .await;
    every_night(&api.billing).await;
    assert_eq!(count(&pool, "SELECT count(*) FROM departures").await, 0);
}

/// L'api s'arrête entre la prise d'un accusé et son envoi : il repart, pris trop longtemps sans être parti.
#[sqlx::test]
async fn an_acknowledgement_taken_and_never_sent_goes_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", None).await;
    assert_eq!(written(&api, &pool).await.len(), 1);
    sql(
        &pool,
        "UPDATE departures SET mailed_at = NULL, mail_taken_at = now() - interval '1 hour'",
    )
    .await;

    every_night(&api.billing).await;

    assert_eq!(written(&api, &pool).await.len(), 2);
}

/// Pendant les deux mois à moitié prix, l'accusé dit ce qui est payé.
#[sqlx::test]
async fn a_stop_at_half_price_says_what_is_paid(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    assert_eq!(ask(&api, &session, "stay", None).await.body["can_take_offer"], false);
    ask(&api, &session, "stop", None).await;

    let sent = written(&api, &pool).await;

    assert!(sent[0].text.contains("(4,49\u{a0}€)"), "{}", sent[0].text);
}
