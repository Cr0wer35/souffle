//! `GET /v1/admin/people`: when, how many and how much, for the back office alone.

use serde_json::{Value, json};
use sqlx::PgPool;

use super::back_office::{cookie, read};
use super::{Api, sql};

const PEOPLE: &str = "/v1/admin/people";

#[sqlx::test]
async fn each_person_has_their_count_and_nothing_they_said(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    for email in ["camille@example.fr", "karim@example.fr", "nadia@example.fr"] {
        api.sign_in(email).await;
    }
    sql(
        &pool,
        "UPDATE accounts SET blocked_at = now() WHERE email = 'nadia@example.fr'",
    )
    .await;
    // Deux dictées et une mise au propre comptent ; un refus ne compte pas ; il y a 31 jours, plus rien ne compte.
    sql(
        &pool,
        "INSERT INTO usage_events (account_id, kind, status, cost_microdollars, at)
         SELECT a.id, u.kind, u.status, u.cost, now() - u.ago
         FROM accounts a JOIN (VALUES
             ('camille@example.fr', 'dictation', 'ok', 1000000, interval '1 day'),
             ('camille@example.fr', 'dictation', 'ok', 500000, interval '2 days'),
             ('camille@example.fr', 'messages', 'ok', 500000, interval '2 days'),
             ('camille@example.fr', 'dictation', 'daily_limit_reached', 0, interval '3 days'),
             ('karim@example.fr', 'dictation', 'ok', 9000000, interval '31 days')
         ) AS u (email, kind, status, cost, ago) ON u.email = a.email",
    )
    .await;
    let cookie = cookie(&api).await;

    let body = read(&api, PEOPLE, &cookie).await;

    assert_eq!(body["total"], 3);
    let people = body["people"].as_array().unwrap();
    let seen: Vec<[&Value; 4]> = people
        .iter()
        .map(|one| {
            [
                &one["email"],
                &one["plan"],
                &one["dictations"],
                &one["estimated_cost_eur"],
            ]
        })
        .collect();
    assert_eq!(
        seen,
        [
            [&json!("camille@example.fr"), &json!("trial"), &json!(2), &json!(1.0)],
            [&json!("karim@example.fr"), &json!("trial"), &json!(0), &json!(0.0)],
            [&json!("nadia@example.fr"), &json!("blocked"), &json!(0), &json!(0.0)],
        ]
    );
    assert!(people[1]["last_used_at"].is_string());
    assert!(people[2]["last_used_at"].is_null());
}
