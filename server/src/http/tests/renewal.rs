//! The notice before a yearly renewal (code de la consommation, L. 215-1): one to three months ahead, once per period.

use std::sync::atomic::Ordering;

use serde_json::{Value, json};
use sqlx::PgPool;
use time::{Duration, OffsetDateTime};

use super::Api;
use super::billing::after_the_trial;
use super::stripe::{lifetime, subscription};
use crate::billing::every_night;

fn renewing(interval: &str, in_days: i64) -> Value {
    let mut renewing = subscription("cus_1", "active", interval);
    let ends_at = OffsetDateTime::now_utc() + Duration::days(in_days);
    renewing["items"]["data"][0]["current_period_end"] = json!(ends_at.unix_timestamp());
    renewing
}

fn notices(api: &Api) -> Vec<String> {
    let sent = api.mailer.sent.lock().unwrap();
    let notices = sent.iter().filter(|email| email.subject.contains("se renouvelle"));
    notices.map(|email| email.text.clone()).collect()
}

#[sqlx::test]
async fn a_yearly_renewal_is_announced_once_per_period(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    for (in_days, expected, why) in [
        (100, 0, "too early for the law"),
        (45, 1, "in time"),
        (44, 1, "the next night"),
        (40, 1, "a period that Stripe moved by some days"),
        (25, 1, "already said"),
        (365, 1, "renewed"),
        (45, 2, "a year later"),
    ] {
        if why == "a year later" {
            super::sql(
                &pool,
                "UPDATE customers SET renewal_noticed_for = now() - interval '320 days'",
            )
            .await;
        }
        api.stripe.has_subscriptions(vec![renewing("year", in_days)]);
        every_night(&api.billing).await;
        assert_eq!(notices(&api).len(), expected, "{why}");
    }
    let text = &notices(&api)[0];
    for said in [
        "84,99\u{a0}€",
        "Résiliez avant le ",
        "Réglages › Compte",
        "https://site.test/resilier",
    ] {
        assert!(text.contains(said), "{said} not in {text}");
    }
}

#[sqlx::test]
async fn only_who_will_pay_again_by_the_year_is_told(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    let mut stopped = renewing("year", 45);
    stopped["cancel_at"] = stopped["items"]["data"][0]["current_period_end"].clone();
    for (subscriptions, pages) in [
        (vec![renewing("month", 45)], Vec::new()),
        (vec![stopped], Vec::new()),
        (vec![renewing("year", 45)], vec![lifetime("cus_1", "paid", false)]),
        (Vec::new(), Vec::new()),
    ] {
        api.stripe.has_subscriptions(subscriptions);
        api.stripe.has_pages(pages);
        every_night(&api.billing).await;
    }
    assert!(notices(&api).is_empty());
}

#[sqlx::test]
async fn a_notice_that_did_not_leave_goes_the_next_night(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    api.stripe.has_subscriptions(vec![renewing("year", 45)]);
    api.mailer
        .refuses(Some("Votre abonnement annuel se renouvelle bientôt"));
    every_night(&api.billing).await;
    assert_eq!(api.mailer.refused.load(Ordering::Relaxed), 1);
    // La loi veut cet avis : nous savons le jour même qu'il n'est pas parti.
    super::refunds::sent(&api, "Souffle\u{a0}: un e-mail obligatoire n’est pas parti", 1).await;
    api.mailer.refuses(None);

    every_night(&api.billing).await;
    every_night(&api.billing).await;

    assert_eq!(notices(&api).len(), 1);
}

/// L'api s'arrête entre la prise de l'avis et son envoi : il repart la nuit suivante.
#[sqlx::test]
async fn a_notice_taken_and_never_sent_goes_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    after_the_trial(&pool, &api).await;
    api.stripe.has_subscriptions(vec![renewing("year", 45)]);
    every_night(&api.billing).await;
    assert_eq!(notices(&api).len(), 1);
    super::sql(
        &pool,
        "UPDATE customers SET renewal_noticed_for = NULL, renewal_notice_taken_at = now() - interval '1 hour'",
    )
    .await;

    every_night(&api.billing).await;

    assert_eq!(notices(&api).len(), 2);
}
