//! The day's budget shared by the accounts that do not pay, and the one e-mail that says it is spent.

use std::sync::atomic::Ordering;
use std::time::Duration;

use axum::http::{Method, StatusCode};
use serde_json::json;
use sqlx::PgPool;

use super::{Api, Setup, count, sql, test_allowances, test_caps, token_request, until};
use crate::auth::limits::SignInCaps;
use crate::usage::access::Allowances;
use crate::usage::budget::Budget;
use crate::usage::record::{self, Status, TextUsage};

/// Three meeting tokens, for the trials; as much for the testers.
async fn with_a_small_budget(pool: &PgPool) -> Api {
    let allowances = Allowances {
        trials_daily_microdollars: 405_000,
        testers_daily_microdollars: 405_000,
        ..test_allowances()
    };
    let setup = Setup {
        allowances,
        ..Setup::default()
    };
    Api::with(pool.clone(), setup).await
}

async fn ask(api: &Api, session: &str, purpose: &str) -> super::Answer {
    let token = token_request(purpose);
    let report = json!({ "token_id": token["token_id"], "seconds": 0 });
    let answer = api
        .call(Method::POST, "/v1/transcription/token", Some(session), Some(token))
        .await;
    if answer.status == StatusCode::OK {
        api.call(Method::POST, "/v1/transcription/usage", Some(session), Some(report))
            .await;
    }
    answer
}

fn alerts(api: &Api) -> Vec<String> {
    let sent = api.mailer.sent.lock().unwrap();
    let alerts = sent.iter().filter(|email| !email.text.contains("token="));
    alerts.map(|email| format!("{} {}", email.to, email.subject)).collect()
}

/// The first alert, then the time for a second one to show up if there were one.
pub async fn only_alert(api: &Api) -> String {
    until("an alert", async || !alerts(api).is_empty()).await;
    tokio::time::sleep(Duration::from_millis(100)).await;
    let alerts = alerts(api);
    assert_eq!(alerts.len(), 1, "{alerts:?}");
    alerts[0].clone()
}

#[sqlx::test]
async fn accounts_that_lie_about_their_seconds_still_spend_it_together(pool: PgPool) {
    let api = with_a_small_budget(&pool).await;
    let camille = api.sign_in("camille@example.fr").await;
    let dominique = api.sign_in("dominique@example.fr").await;
    for session in [&camille, &dominique, &camille] {
        assert_eq!(ask(&api, session, "meeting_mic").await.status, StatusCode::OK);
    }

    let token = ask(&api, &dominique, "dictation").await;
    let text =
        json!({ "model": "claude-haiku-5-5", "max_tokens": 10, "messages": [{ "role": "user", "content": "a" }] });
    let text = api
        .call(Method::POST, "/v1/messages", Some(&dominique), Some(text))
        .await;

    assert_eq!(token.status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(token.body["code"], "free_budget_reached");
    assert!(token.body["resets_at"].is_string());
    assert_eq!(text.body["code"], "free_budget_reached");
    assert_eq!(api.upstream.received().len(), 3);
    assert_eq!(
        only_alert(&api).await,
        "mathis@example.fr Souffle\u{a0}: budget des essais atteint aujourd’hui"
    );
}

/// Sonnet, allowed to write 16 000 tokens: 16 cents at most, known before the call.
fn long_text() -> serde_json::Value {
    json!({ "model": "claude-sonnet-5-5", "max_tokens": 16_000, "messages": [{ "role": "user", "content": "a" }] })
}

#[sqlx::test]
async fn text_calls_still_running_already_take_their_part(pool: PgPool) {
    let api = with_a_small_budget(&pool).await;
    let mut sessions = Vec::new();
    for person in ["camille", "dominique", "claude", "sacha", "alix", "charlie"] {
        sessions.push(api.sign_in(&format!("{person}@example.fr")).await);
    }
    api.upstream.answer_after(Duration::from_millis(500));

    let mut calls = tokio::task::JoinSet::new();
    for session in &sessions {
        let request = api.request(Method::POST, "/v1/messages", Some(session), Some(long_text()));
        calls.spawn(api.send_owned(request));
    }
    let statuses = calls.join_all().await;

    let passed = statuses.iter().filter(|status| **status == StatusCode::OK).count();
    assert_eq!(passed, 2, "40 cents hold two calls of 16: {statuses:?}");
    assert_eq!(api.upstream.received().len(), 2);
    let told = count(&pool, "SELECT count(*) FROM usage_events WHERE status = 'rate_limited'").await;
    assert_eq!(told, 4, "to try again: the room comes back");
    assert!(alerts(&api).is_empty());
}

#[sqlx::test]
async fn a_call_that_ended_takes_only_what_it_cost(pool: PgPool) {
    let api = with_a_small_budget(&pool).await;
    let session = api.sign_in("camille@example.fr").await;

    for call in 0..4 {
        let answer = api
            .call(Method::POST, "/v1/messages", Some(&session), Some(long_text()))
            .await;
        assert_eq!(answer.status, StatusCode::OK, "call {call}: {}", answer.body);
    }
}

#[sqlx::test]
async fn a_call_whose_cost_is_a_guess_keeps_its_whole_part(pool: PgPool) {
    let account: uuid::Uuid = uuid::Uuid::new_v4();
    let mut conn = pool.acquire().await.unwrap();
    for is_a_guess in [true, false] {
        let id = record::text_started(&mut conn, account, Some(Budget::Trials), "claude-sonnet-5-5", 1000);
        let usage = TextUsage {
            cost_microdollars: 300,
            is_a_guess,
            ..TextUsage::default()
        };
        record::text_ended(&pool, id.await.unwrap(), &usage, Status::Ok)
            .await
            .unwrap();
    }

    let kept = "SELECT sum(unpaid_microdollars)::bigint FROM usage_events";
    assert_eq!(count(&pool, kept).await, 1000 + 300);
    let own = "SELECT sum(cost_microdollars)::bigint FROM usage_events";
    assert_eq!(count(&pool, own).await, 600);
}

#[sqlx::test]
async fn trials_never_shut_the_testers_out(pool: PgPool) {
    let api = with_a_small_budget(&pool).await;
    let trial = api.sign_in("camille@example.fr").await;
    let tester = api.sign_in("dominique@example.fr").await;
    sql(
        &pool,
        "UPDATE accounts SET free_until = now() + interval '30 days' WHERE email = 'dominique@example.fr'",
    )
    .await;
    for _ in 0..3 {
        ask(&api, &trial, "meeting_mic").await;
    }

    let refused = ask(&api, &trial, "meeting_mic").await;
    let allowed = ask(&api, &tester, "meeting_mic").await;

    assert_eq!(refused.body["code"], "free_budget_reached");
    assert_eq!(allowed.status, StatusCode::OK, "{}", allowed.body);
}

#[sqlx::test]
async fn what_was_spent_yesterday_is_forgotten(pool: PgPool) {
    let api = with_a_small_budget(&pool).await;
    let session = api.sign_in("camille@example.fr").await;
    for _ in 0..3 {
        ask(&api, &session, "meeting_mic").await;
    }
    sql(&pool, "UPDATE usage_events SET at = at - interval '1 day'").await;

    assert_eq!(ask(&api, &session, "meeting_mic").await.status, StatusCode::OK);
}

#[sqlx::test]
async fn an_alert_that_could_not_leave_goes_with_the_next_refusal(pool: PgPool) {
    let api = with_a_small_budget(&pool).await;
    let session = api.sign_in("camille@example.fr").await;
    for _ in 0..3 {
        ask(&api, &session, "meeting_mic").await;
    }

    api.mailer.down.store(true, Ordering::Relaxed);
    ask(&api, &session, "dictation").await;
    until("a refused alert, forgotten", async || {
        api.mailer.refused.load(Ordering::Relaxed) == 1 && count(&pool, "SELECT count(*) FROM alerts").await == 0
    })
    .await;
    api.mailer.down.store(false, Ordering::Relaxed);
    ask(&api, &session, "dictation").await;
    only_alert(&api).await;
}

#[sqlx::test]
async fn the_admins_hear_that_no_sign_in_e_mail_is_left(pool: PgPool) {
    let caps = SignInCaps {
        mails_per_day: 1,
        ..test_caps()
    };
    let setup = Setup {
        caps,
        ..Setup::default()
    };
    let api = Api::with(pool, setup).await;
    api.request_link("camille@example.fr").await;

    for address in ["dominique@example.fr", "claude@example.fr"] {
        assert_eq!(api.request_link(address).await.body["code"], "rate_limited");
    }

    only_alert(&api).await;
}
