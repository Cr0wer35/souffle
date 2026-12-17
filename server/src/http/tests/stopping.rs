//! Stopping a subscription at the end of what is paid, and taking it back.

use axum::http::{Method, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::{Duration, OffsetDateTime};

use super::billing::{after_the_trial, plan, tell};
use super::stripe::{last_invoice_status, lifetime, stopped_at_stripe, subscription, subscription_begun};
use super::withdrawal::{billing, days_ago};
use super::{Answer, Api, count, sql, until};
use crate::billing::every_night;

pub async fn ask(api: &Api, session: &str, what: &str, body: Option<Value>) -> Answer {
    let path = format!("/v1/billing/{what}");
    api.call(Method::POST, &path, Some(session), body).await
}

/// A subscriber by the month, bought ten days ago.
pub async fn subscriber(pool: &PgPool, api: &Api) -> String {
    let session = after_the_trial(pool, api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    assert_eq!(tell(api, "cus_1").await, StatusCode::OK);
    session
}

fn changes(api: &Api) -> usize {
    api.stripe.received(Method::POST, "/v1/subscriptions/sub_month").len()
}

#[sqlx::test]
async fn a_stopped_subscription_runs_until_the_end_and_can_be_taken_back(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let ends_at = billing(&api, &session).await["subscription"]["ends_at"].clone();

    for time in ["once", "twice"] {
        let stopped = ask(&api, &session, "stop", None).await;
        assert_eq!(stopped.status, StatusCode::OK, "{time}: {}", stopped.body);
        assert_eq!(stopped.body["subscription"]["state"], "ending", "{time}");
        assert_eq!(stopped.body["subscription"]["ends_at"], ends_at, "{time}");
        assert_eq!(
            stopped.body,
            billing(&api, &session).await,
            "the answer is the new state"
        );
    }
    assert_eq!(changes(&api), 1, "already stopped: nothing to ask");
    assert_eq!(plan(&api, &session).await, "subscriber", "what is paid is used");
    let sent = &api.stripe.received(Method::POST, "/v1/subscriptions/sub_month")[0];
    assert_eq!(sent.field("cancel_at_period_end"), Some("true"));

    for time in ["once", "twice"] {
        let back = ask(&api, &session, "resume", None).await;
        assert_eq!(back.status, StatusCode::OK, "{time}: {}", back.body);
        assert_eq!(back.body["subscription"]["state"], "active", "{time}");
    }
    assert_eq!(changes(&api), 2);
    assert!(api.stripe.received(Method::POST, "/v1/refunds").is_empty());
}

/// Le portail écrit une date, sans « à la fin de la période » : la reprise doit l'effacer aussi.
#[sqlx::test]
async fn what_the_portal_stopped_is_taken_back_too(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let mut stopped = subscription("cus_1", "active", "month");
    stopped["cancel_at"] = stopped["items"]["data"][0]["current_period_end"].clone();
    api.stripe.has_subscriptions(vec![stopped]);

    let back = ask(&api, &session, "resume", None).await;

    assert_eq!(back.body["subscription"]["state"], "active", "{}", back.body);
}

/// Un changement de formule prévu pour plus tard tient l'abonnement : Stripe refuse tout autre changement.
#[sqlx::test]
async fn a_planned_change_of_price_does_not_hold_who_leaves(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let mut planned = subscription("cus_1", "active", "month");
    planned["schedule"] = json!("sub_sched_1");
    api.stripe.has_subscriptions(vec![planned]);

    let stopped = ask(&api, &session, "stop", None).await;

    assert_eq!(stopped.body["subscription"]["state"], "ending", "{}", stopped.body);
}

/// Rien n'est payé de la période en cours : attendre sa fin laisserait Stripe réessayer la carte.
#[sqlx::test]
async fn with_a_refused_card_it_stops_at_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let mut refused = subscription("cus_1", "past_due", "month");
    let yesterday = (OffsetDateTime::now_utc() - Duration::days(1)).unix_timestamp();
    refused["items"]["data"][0]["current_period_start"] = json!(yesterday);
    api.stripe.has_subscriptions(vec![refused]);
    tell(&api, "cus_1").await;
    assert_eq!(plan(&api, &session).await, "subscriber", "in its days of grace");

    let back = ask(&api, &session, "resume", None).await;
    assert_eq!(back.body["code"], "card_refused", "only a new card settles that");
    for time in ["once", "twice"] {
        let stopped = ask(&api, &session, "stop", None).await;
        assert_eq!(stopped.status, StatusCode::OK, "{time}: {}", stopped.body);
        assert_eq!(stopped.body["subscription"], json!(null), "{time}");
    }

    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    assert_eq!(
        last_invoice_status(&api.stripe, "sub_month"),
        "void",
        "« vous ne devez rien » is true, and Stripe stops asking"
    );
    assert_eq!(plan(&api, &session).await, "free");
    assert_eq!(
        ask(&api, &session, "resume", None).await.body["code"],
        "no_subscription"
    );
    acknowledged(&api, 1).await;
}

/// A subscriber by the month whose renewal was refused yesterday: its last invoice is open.
async fn refused(pool: &PgPool, api: &Api) -> String {
    let session = after_the_trial(pool, api).await;
    let mut refused = subscription("cus_1", "past_due", "month");
    let yesterday = (OffsetDateTime::now_utc() - Duration::days(1)).unix_timestamp();
    refused["items"]["data"][0]["current_period_start"] = json!(yesterday);
    api.stripe.has_subscriptions(vec![refused]);
    tell(api, "cus_1").await;
    session
}

/// La facture est annulée chez Stripe, sa réponse se perd : redemandé, c'est fait ; la nuit le constate et l'accuse.
#[sqlx::test]
async fn a_void_whose_answer_is_lost_is_finished_by_the_night(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = refused(&pool, &api).await;
    api.stripe.loses_the_answer_of_the_next_void();

    let lost = ask(&api, &session, "stop", None).await;
    assert_eq!(lost.body["code"], "upstream_unavailable", "{}", lost.body);
    let again = ask(&api, &session, "stop", None).await;
    assert_eq!(again.status, StatusCode::OK, "{}", again.body);
    assert_eq!(again.body["subscription"], json!(null));
    every_night(&api.billing).await;

    assert_eq!(last_invoice_status(&api.stripe, "sub_month"), "void");
    acknowledged(&api, 1).await;
}

/// Stripe refuse d'annuler la facture : rien n'écrit « vous ne devez rien » tant que c'est faux, et nous le savons. Annulée
/// à la main, la nuit suivante accuse la résiliation.
#[sqlx::test]
async fn a_void_refused_is_told_to_us_and_never_written_as_done(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = refused(&pool, &api).await;
    api.stripe.refuses_to_void(true);

    ask(&api, &session, "stop", None).await;
    every_night(&api.billing).await;

    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    until("the alert", async || {
        let sent = api.mailer.sent.lock().unwrap();
        sent.iter().any(|email| email.subject.contains("facture"))
    })
    .await;
    acknowledged(&api, 0).await;

    api.stripe.refuses_to_void(false);
    every_night(&api.billing).await;
    assert_eq!(last_invoice_status(&api.stripe, "sub_month"), "void");
    acknowledged(&api, 1).await;
}

#[sqlx::test]
async fn without_a_subscription_there_is_nothing_to_stop(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    for what in ["stop", "resume"] {
        let answer = ask(&api, &session, what, None).await;
        assert_eq!(
            (answer.status, &answer.body["code"]),
            (StatusCode::CONFLICT, &json!("no_subscription")),
            "never a customer: {what}"
        );
        let nobody = api.call(Method::POST, &format!("/v1/billing/{what}"), None, None).await;
        assert_eq!(nobody.status, StatusCode::UNAUTHORIZED);
    }
    let session = after_the_trial(&pool, &api).await;
    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    tell(&api, "cus_1").await;
    for what in ["stop", "resume"] {
        assert_eq!(
            ask(&api, &session, what, None).await.body["code"],
            "no_subscription",
            "for life: {what}"
        );
    }
}

#[sqlx::test]
async fn stripe_away_stops_nothing_and_says_so(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.goes_down(true);

    for what in ["stop", "resume"] {
        let answer = ask(&api, &session, what, Some(json!({ "reason": "other" }))).await;
        assert_eq!(answer.body["code"], "upstream_unavailable", "{what}");
    }

    assert_eq!(billing(&api, &session).await["subscription"]["state"], "active");
    assert_eq!(count(&pool, "SELECT count(*) FROM leaving_reasons").await, 0);
    assert_eq!(count(&pool, "SELECT count(*) FROM departures").await, 0);
}

/// Une raison parmi cinq, comptée une fois par départ, sans rien qui dise de qui.
#[sqlx::test]
async fn the_reason_is_counted_and_tied_to_nobody(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    for refused in [
        json!({ "reason": "Trop cher, Lemoine" }),
        json!("other"),
        json!({ "reason": 3 }),
    ] {
        let answer = ask(&api, &session, "stop", Some(refused)).await;
        assert_eq!(answer.status, StatusCode::BAD_REQUEST);
        assert!(
            !answer.body.to_string().contains("Lemoine"),
            "not repeated: {}",
            answer.body
        );
    }
    assert_eq!(changes(&api), 0);

    for body in [
        Some(json!({ "reason": "too_expensive" })),
        Some(json!({ "reason": "other" })),
    ] {
        ask(&api, &session, "stop", body).await;
    }
    ask(&api, &session, "resume", None).await;
    ask(&api, &session, "stop", Some(json!({ "reason": null }))).await;

    let rows: Vec<Value> = sqlx::query_scalar("SELECT to_jsonb(r) - 'day' FROM leaving_reasons r ORDER BY reason")
        .fetch_all(&pool)
        .await
        .unwrap();
    assert_eq!(
        rows,
        [
            json!({ "action": "stop", "reason": "too_expensive", "times": 1 }),
            json!({ "action": "stop", "reason": "unsaid", "times": 1 }),
        ],
        "asked twice, counted once"
    );
}

#[sqlx::test]
async fn the_back_office_counts_the_reasons_of_its_period(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", Some(json!({ "reason": "too_expensive" }))).await;
    ask(&api, &session, "withdraw", None).await;
    sql(
        &pool,
        "INSERT INTO leaving_reasons VALUES ('2026-01-31', 'stop', 'other', 9), ('2026-02-01', 'stop', 'other', 2),
                ('2026-02-28', 'stop', 'other', 1), ('2026-02-28', 'withdraw', 'works_badly', 4)",
    )
    .await;
    let today: String = sqlx::query_scalar("SELECT ((now() AT TIME ZONE 'Europe/Paris')::date)::text")
        .fetch_one(&pool)
        .await
        .unwrap();
    let cookie = super::back_office::cookie(&api).await;
    for (from, to, leaving) in [
        (
            "2026-02-01",
            "2026-02-28",
            json!({ "stop": { "other": 3 }, "withdraw": { "works_badly": 4 } }),
        ),
        (
            today.as_str(),
            today.as_str(),
            json!({ "stop": { "too_expensive": 1 }, "withdraw": { "unsaid": 1 } }),
        ),
        ("2025-01-01", "2025-01-02", json!({ "stop": {}, "withdraw": {} })),
    ] {
        let path = format!("/v1/admin/stats?from={from}&to={to}");
        let stats = api
            .call_with_headers(Method::GET, &path, None, &[("cookie", &cookie)], None)
            .await;
        assert_eq!(stats.body["leaving"], leaving, "{from}: {}", stats.body);
    }
}

/// Stripe arrête l'abonnement, sa réponse se perd : la personne lit « pas fait », la nuit le constate et l'accuse.
#[sqlx::test]
async fn a_stop_whose_answer_is_lost_is_acknowledged_by_the_night(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.loses_the_answer_of_the_next_change();

    let lost = ask(&api, &session, "stop", Some(json!({ "reason": "too_expensive" }))).await;
    assert_eq!(lost.body["code"], "upstream_unavailable");
    every_night(&api.billing).await;

    let done = "SELECT count(*) FROM departures WHERE action = 'stop' AND done_at IS NOT NULL";
    assert_eq!(count(&pool, done).await, 1);
    let counted = "SELECT sum(times)::bigint FROM leaving_reasons WHERE action = 'stop' AND reason = 'too_expensive'";
    assert_eq!(count(&pool, counted).await, 1);
    until("the acknowledgement leaves", async || {
        let sent = api.mailer.sent.lock().unwrap();
        sent.iter()
            .any(|email| email.subject == "Votre résiliation est enregistrée")
    })
    .await;
}

/// Perdue, puis reprise avant la nuit : rien n'est écrit d'un arrêt que la personne a repris.
#[sqlx::test]
async fn a_lost_stop_taken_back_is_not_acknowledged(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.loses_the_answer_of_the_next_change();
    ask(&api, &session, "stop", None).await;
    assert_eq!(ask(&api, &session, "resume", None).await.status, StatusCode::OK);

    every_night(&api.billing).await;

    let owed = "SELECT count(*) FROM departures WHERE undone_at IS NULL";
    assert_eq!(count(&pool, owed).await, 0);
    assert_eq!(billing(&api, &session).await["subscription"]["state"], "active");
}

/// Il ne reste qu'un abonnement arrêté depuis longtemps : rien à résilier.
#[sqlx::test]
async fn an_old_cancelled_subscription_is_nothing_to_stop(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let old = subscription_begun("cus_1", "canceled", "month", days_ago(100));
    api.stripe.has_subscriptions(vec![old]);
    tell(&api, "cus_1").await;

    let answer = ask(&api, &session, "stop", None).await;

    assert_eq!(
        (answer.status, &answer.body["code"]),
        (StatusCode::CONFLICT, &json!("no_subscription"))
    );
}

const STOPPED: &str = "Votre résiliation est enregistrée";

/// Repris, la réponse perdue ; repris encore, déjà actif ; puis arrêté de nouveau : ce nouvel arrêt a son propre accusé.
#[sqlx::test]
async fn a_lost_resume_answer_does_not_swallow_the_next_stop(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", None).await;
    acknowledged(&api, 1).await;
    api.stripe.loses_the_answer_of_the_next_change();
    assert_eq!(
        ask(&api, &session, "resume", None).await.body["code"],
        "upstream_unavailable"
    );
    assert_eq!(ask(&api, &session, "resume", None).await.status, StatusCode::OK);

    ask(&api, &session, "stop", None).await;

    acknowledged(&api, 2).await;
}

/// Repris sur le portail de Stripe : l'arrêt d'avant ne dit plus vrai, et l'arrêt suivant est accusé.
#[sqlx::test]
async fn a_subscription_resumed_at_the_portal_undoes_the_earlier_stop(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", None).await;
    acknowledged(&api, 1).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    tell(&api, "cus_1").await;
    let undone = "SELECT count(*) FROM departures WHERE action = 'stop' AND undone_at IS NOT NULL";
    assert_eq!(count(&pool, undone).await, 1);

    ask(&api, &session, "stop", None).await;

    acknowledged(&api, 2).await;
}

/// Exactly that many acknowledgements of a stop, once the server had the time to send them.
async fn acknowledged(api: &Api, how_many: usize) {
    let stopped = || {
        let sent = api.mailer.sent.lock().unwrap();
        sent.iter().filter(|email| email.subject == STOPPED).count()
    };
    until("the acknowledgement leaves", async || stopped() >= how_many).await;
    tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    assert_eq!(stopped(), how_many);
}

/// Résilié sur le portail de Stripe, qui ne devrait pas le permettre : écrit quand même, et accusé une seule fois, avec
/// l'heure que Stripe donne à la demande.
#[sqlx::test]
async fn a_stop_made_at_the_portal_is_written_and_acknowledged_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    let asked = OffsetDateTime::now_utc() - Duration::hours(2);
    let stopped = stopped_at_stripe(
        subscription("cus_1", "active", "month"),
        asked,
        "cancellation_requested",
    );
    api.stripe.has_subscriptions(vec![stopped]);

    tell(&api, "cus_1").await;
    tell(&api, "cus_1").await;
    every_night(&api.billing).await;

    acknowledged(&api, 1).await;
    let written = "SELECT count(*) FROM departures WHERE action = 'stop' AND done_at IS NOT NULL
                   AND abs(extract(epoch FROM asked_at - (now() - interval '2 hours'))) < 60";
    assert_eq!(count(&pool, written).await, 1, "one row, asked when Stripe says");
    assert_eq!(billing(&api, &session).await["subscription"]["state"], "ending");

    // Demandé ensuite dans l'app : déjà résilié, déjà accusé.
    assert_eq!(ask(&api, &session, "stop", None).await.status, StatusCode::OK);
    acknowledged(&api, 1).await;
}

/// Stripe l'arrête de lui-même (un litige, une carte refusée) : personne n'a résilié, rien n'accuse une résiliation.
#[sqlx::test]
async fn a_stop_stripe_made_by_itself_is_not_acknowledged_as_asked(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    for reason in ["payment_disputed", "payment_failed", "canceled_by_retention_policy"] {
        let at = OffsetDateTime::now_utc() - Duration::hours(2);
        let stopped = stopped_at_stripe(subscription("cus_1", "active", "month"), at, reason);
        api.stripe.has_subscriptions(vec![stopped]);
        tell(&api, "cus_1").await;
        every_night(&api.billing).await;
    }

    assert_eq!(billing(&api, &session).await["subscription"]["state"], "ending");
    assert_eq!(count(&pool, "SELECT count(*) FROM departures").await, 0);
    acknowledged(&api, 0).await;
}

/// Renoncé, et Stripe refuse encore de l'arrêter : il n'y a plus rien à résilier, et rien n'accuse une résiliation.
#[sqlx::test]
async fn a_withdrawn_subscription_is_nothing_to_stop(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_to_cancel(true);
    ask(&api, &session, "withdraw", None).await;

    let answer = ask(&api, &session, "stop", None).await;

    assert_eq!(
        (answer.status, &answer.body["code"]),
        (StatusCode::CONFLICT, &json!("no_subscription")),
        "{}",
        answer.body
    );
    assert_eq!(
        count(&pool, "SELECT count(*) FROM departures WHERE action = 'stop'").await,
        0
    );
    assert_eq!(changes(&api), 0, "nothing asked of Stripe");
}

/// Le portail écrit une date de fin, et Stripe ne dit pas quand elle a été demandée : l'arrêt est écrit à l'heure où nous
/// l'apprenons, et accusé.
#[sqlx::test]
async fn a_stop_stripe_gives_no_time_to_is_written_when_we_learn_of_it(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    subscriber(&pool, &api).await;
    let mut stopped = subscription("cus_1", "active", "month");
    stopped["cancel_at"] = stopped["items"]["data"][0]["current_period_end"].clone();
    api.stripe.has_subscriptions(vec![stopped]);

    tell(&api, "cus_1").await;

    acknowledged(&api, 1).await;
    let written = "SELECT count(*) FROM departures WHERE action = 'stop' AND asked_at > now() - interval '1 minute'";
    assert_eq!(count(&pool, written).await, 1);
}

/// Arrêté, puis repris. Un événement de Stripe lit « en fin de période » juste avant que la reprise soit faite, et finit
/// après elle : il n'écrit pas un arrêt que la personne vient de reprendre.
#[sqlx::test]
async fn a_reading_begun_before_a_resume_writes_no_stop(pool: PgPool) {
    use std::time::Duration as Wait;
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", None).await;
    acknowledged(&api, 1).await;

    // B, la première lecture de la reprise, dure 800 ms : la reprise attend avant de demander à Stripe.
    api.stripe.next_reading_takes(Wait::from_millis(800));
    let resume = ask(&api, &session, "resume", None);
    let event = async {
        tokio::time::sleep(Wait::from_millis(50)).await;
        until("B is being read", async || api.stripe.is_being_read()).await;
        // A, un événement de Stripe : commencé après B, il lit « ending », et sa réponse arrive après la reprise.
        api.stripe.next_reading_takes(Wait::from_millis(1300));
        let told = tell(&api, "cus_1");
        let then = async {
            tokio::time::sleep(Wait::from_millis(50)).await;
            until("A is being read", async || api.stripe.is_being_read()).await;
            // C, la dernière lecture de la reprise, écrit après A.
            api.stripe.next_reading_takes(Wait::from_millis(1200));
        };
        tokio::join!(told, then).0
    };
    let (back, told) = tokio::join!(resume, event);
    assert_eq!(told, StatusCode::OK);
    assert_eq!(back.body["subscription"]["state"], "active", "{}", back.body);

    let living = "SELECT count(*) FROM departures WHERE action = 'stop' AND undone_at IS NULL";
    assert_eq!(count(&pool, living).await, 0, "resumed: no stop stands");
    acknowledged(&api, 1).await;
}

/// Deux événements de Stripe en même temps pour le même arrêt fait au portail : une ligne, un e-mail.
#[sqlx::test]
async fn two_events_at_once_write_one_stop(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    subscriber(&pool, &api).await;
    let asked = OffsetDateTime::now_utc() - Duration::hours(2);
    let stopped = stopped_at_stripe(
        subscription("cus_1", "active", "month"),
        asked,
        "cancellation_requested",
    );
    let living = "SELECT count(*) FROM departures WHERE action = 'stop' AND undone_at IS NULL";
    for _ in 0..20 {
        sql(&pool, "UPDATE departures SET undone_at = now() WHERE undone_at IS NULL").await;
        api.stripe.has_subscriptions(vec![stopped.clone()]);
        let told = tokio::join!(tell(&api, "cus_1"), tell(&api, "cus_1"), tell(&api, "cus_1"));
        assert_eq!(told, (StatusCode::OK, StatusCode::OK, StatusCode::OK));
        assert_eq!(count(&pool, living).await, 1);
    }
}

/// Renoncé, et Stripe refuse de l'arrêter ; un autre abonnement est pris, puis résilié. Quand le premier s'arrête enfin,
/// la résiliation du second tient toujours : elle n'est pas accusée une seconde fois.
#[sqlx::test]
async fn the_end_of_a_withdrawn_subscription_leaves_the_stop_of_another(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    api.stripe.refuses_to_cancel(true);
    ask(&api, &session, "withdraw", None).await;
    let first = api.stripe.subscription("sub_month");
    api.stripe
        .has_subscriptions(vec![first, subscription("cus_1", "active", "year")]);
    tell(&api, "cus_1").await;
    assert_eq!(ask(&api, &session, "stop", None).await.status, StatusCode::OK);
    acknowledged(&api, 1).await;

    api.stripe.refuses_to_cancel(false);
    every_night(&api.billing).await;

    assert_eq!(api.stripe.subscription("sub_month")["status"], "canceled");
    let living = "SELECT count(*) FROM departures WHERE action = 'stop' AND undone_at IS NULL";
    assert_eq!(count(&pool, living).await, 1, "the stop of the other one stands");
    acknowledged(&api, 1).await;
}

/// Un arrêt demandé ici, relu ensuite par les événements et les nuits : une ligne, un accusé.
#[sqlx::test]
async fn a_stop_asked_here_is_not_acknowledged_again_by_the_reading(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = subscriber(&pool, &api).await;
    ask(&api, &session, "stop", None).await;
    tell(&api, "cus_1").await;
    every_night(&api.billing).await;
    every_night(&api.billing).await;
    tell(&api, "cus_1").await;

    acknowledged(&api, 1).await;
    assert_eq!(
        count(&pool, "SELECT count(*) FROM departures WHERE action = 'stop'").await,
        1
    );
}
