//! What comes in and what each kind of access costs, in `GET /v1/admin/stats`: numbers only.

use axum::http::Method;
use serde_json::json;
use sqlx::PgPool;

use super::admin::stats_path;
use super::{Api, sql};

#[sqlx::test]
async fn who_pays_is_counted_once_at_the_price_they_pay(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("mathis@example.fr").await;
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, offer, state, ends_at, paid_until, lifetime_at)
         SELECT 'cus_' || n, offer, state, now() + left_for, now() + left_for, lifetime_at
         FROM (VALUES
             (1, 'month', 'active', interval '9 days', NULL),
             (2, 'month', 'ending', interval '9 days', NULL),
             (3, 'month', 'card_refused', interval '2 days', NULL),
             (4, 'year', 'active', interval '90 days', NULL),
             (5, 'year', 'active', interval '-1 day', NULL),
             (6, NULL, NULL, NULL, now()),
             (7, 'year', 'active', interval '90 days', now()),
             (8, NULL, NULL, NULL, NULL),
             (9, 'month', 'active', interval '9 days', NULL)
         ) AS c (n, offer, state, left_for, lifetime_at)",
    )
    .await;
    sql(
        &pool,
        "UPDATE customers SET is_discounted = true WHERE stripe_id = 'cus_9'",
    )
    .await;

    let stats = api.call(Method::GET, &stats_path(), Some(&session), None).await;

    assert_eq!(
        stats.body["paying"],
        json!({
            "month": 4, "year": 1, "card_refused": 1, "lifetime": 2,
            // Ce qui se renouvellera : ni l'abonnement arrêté, ni la carte refusée. 899 + 449 (à moitié prix) + 8499 / 12.
            "monthly_cents": 2056,
            "lifetime_cents": 39_800,
        })
    );
}

#[sqlx::test]
async fn each_kind_of_access_has_its_cost(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("mathis@example.fr").await;
    sql(
        &pool,
        "INSERT INTO usage_events (kind, seconds_allowed, cost_microdollars, budget, status)
         VALUES ('dictation', 600, 1000, 'trials', 'ok'), ('dictation', 600, 500, 'trials', 'ok'),
                ('dictation', 600, 20, 'testers', 'ok'), ('dictation', 600, 300, 'free', 'ok'),
                ('dictation', 600, 4000, NULL, 'ok'), ('dictation', 600, 0, NULL, 'weekly_limit_reached')",
    )
    .await;

    let stats = api.call(Method::GET, &stats_path(), Some(&session), None).await;

    assert_eq!(
        stats.body["cost_by_access"],
        json!({ "trial": 1500, "friend": 20, "free": 300, "paying": 4000 })
    );
    assert_eq!(stats.body["cost_microdollars"], 5820, "the parts make the whole");
}
