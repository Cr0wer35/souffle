//! Paying: the page that opens, and what Stripe says afterwards. Nothing the app or a webhook claims gives access.

use std::time::Duration as Wait;

use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use serde_json::{Value, json};
use sqlx::PgPool;
use time::{Duration, OffsetDateTime};

use super::stripe::{self, WEBHOOK_SECRET, lifetime, signature, subscription};
use super::{Answer, Api, Setup, count, sql, test_allowances, token_request};

/// An account past its trial, and its Stripe customer, `cus_1`.
pub async fn after_the_trial(pool: &PgPool, api: &Api) -> String {
    let session = api.sign_in("camille@example.fr").await;
    sql(pool, "UPDATE accounts SET trial_ends_at = now() - interval '1 day'").await;
    let page = checkout(api, &session, "year").await;
    assert_eq!(page.status, StatusCode::OK, "{}", page.body);
    session
}

pub async fn checkout(api: &Api, session: &str, offer: &str) -> Answer {
    let body = Some(json!({ "offer": offer }));
    api.call(Method::POST, "/v1/billing/checkout", Some(session), body)
        .await
}

pub async fn plan(api: &Api, session: &str) -> Value {
    let me = api.call(Method::GET, "/v1/me", Some(session), None).await;
    me.body["plan"].clone()
}

fn event(customer: &str) -> String {
    let object = json!({ "object": "subscription", "customer": customer });
    json!({ "type": "customer.subscription.updated", "livemode": false, "data": { "object": object } }).to_string()
}

fn webhook(body: String, signature: &str) -> Request<Body> {
    Request::post("/stripe/webhook")
        .header("stripe-signature", signature)
        .body(Body::from(body))
        .unwrap()
}

/// « Something changed for this customer », as Stripe sends it.
pub async fn tell(api: &Api, customer: &str) -> StatusCode {
    send_event(api, event(customer)).await
}

pub async fn send_event(api: &Api, body: String) -> StatusCode {
    let signature = signature(WEBHOOK_SECRET, &body, OffsetDateTime::now_utc());
    api.send(webhook(body, &signature)).await.status
}

#[sqlx::test]
async fn paying_opens_a_page_for_this_account_and_this_offer(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let page = checkout(&api, &session, "year").await;

    assert_eq!(page.status, StatusCode::OK, "{}", page.body);
    assert_eq!(page.body["url"], "https://checkout.stripe.test/cs_1");
    let asked = &api.stripe.received(Method::POST, "/v1/checkout/sessions")[0];
    assert_eq!(asked.field("mode"), Some("subscription"));
    assert_eq!(asked.field("customer"), Some("cus_1"));
    assert_eq!(asked.field("line_items[0][price]"), Some("price_of_souffle_year"));
    assert_eq!(asked.headers["authorization"], format!("Bearer {}", stripe::KEY));
    assert!(
        asked.headers.contains_key("stripe-version"),
        "the answers keep the shape we read"
    );
    let customer = &api.stripe.received(Method::POST, "/v1/customers")[0];
    assert_eq!(customer.field("email"), Some("camille@example.fr"));
    assert_eq!(plan(&api, &session).await, "trial", "an open page gives nothing");
}

#[sqlx::test]
async fn the_lifetime_offer_is_paid_once(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    checkout(&api, &session, "lifetime").await;

    let asked = &api.stripe.received(Method::POST, "/v1/checkout/sessions")[0];
    assert_eq!(asked.field("mode"), Some("payment"));
    assert_eq!(asked.field("metadata[offer]"), Some("lifetime"));
    // Without it Stripe offers every way to pay turned on in its dashboard, some of which pay days later.
    assert_eq!(asked.field("allowed_payment_method_types[0]"), Some("card"));
    assert_eq!(asked.field("line_items[0][price]"), Some("price_of_souffle_lifetime"));
}

#[sqlx::test]
async fn two_clicks_make_one_customer_and_leave_one_page_open(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;

    let (one, two) = tokio::join!(checkout(&api, &session, "month"), checkout(&api, &session, "month"));
    assert_eq!((one.status, two.status), (StatusCode::OK, StatusCode::OK));

    assert_eq!(api.stripe.received(Method::POST, "/v1/customers").len(), 1);
    assert_eq!(api.stripe.open_pages(), 1, "paying twice by mistake is not possible");
}

#[sqlx::test]
async fn a_subscription_lifts_the_weekly_limit_by_itself(pool: PgPool) {
    let mut allowances = test_allowances();
    allowances.free_daily_microdollars = 0;
    let setup = Setup {
        allowances,
        ..Setup::default()
    };
    let api = Api::with(pool.clone(), setup).await;
    let session = after_the_trial(&pool, &api).await;
    assert_eq!(plan(&api, &session).await, "free");
    let dictate = || {
        api.call(
            Method::POST,
            "/v1/transcription/token",
            Some(&session),
            Some(token_request("dictation")),
        )
    };
    assert_eq!(dictate().await.body["code"], "free_budget_reached");

    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "year")]);
    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);

    assert_eq!(plan(&api, &session).await, "subscriber");
    assert_eq!(
        dictate().await.status,
        StatusCode::OK,
        "nor is it in the budget of those who do not pay"
    );
    let billing = api.call(Method::GET, "/v1/billing", Some(&session), None).await;
    assert_eq!(billing.body["is_open"], true);
    assert_eq!(billing.body["subscription"]["offer"], "year");
    assert_eq!(billing.body["subscription"]["state"], "active");
}

#[sqlx::test]
async fn only_a_payment_that_stripe_confirms_gives_lifetime_access(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let mut expected = Vec::new();
    for (page, then) in [
        (lifetime("cus_1", "unpaid", false), "free"),
        (lifetime("cus_1", "paid", false), "lifetime"),
        (lifetime("cus_1", "paid", true), "free"),
    ] {
        api.stripe.has_pages(vec![page]);
        assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);
        expected.push((plan(&api, &session).await, then));
    }
    assert!(expected.iter().all(|(plan, then)| plan == then), "{expected:?}");
}

/// The webhook only says « something changed »: what it carries is never believed.
#[sqlx::test]
async fn a_late_or_doubled_event_changes_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    tell(&api, "cus_1").await;
    tell(&api, "cus_1").await;
    assert_eq!(plan(&api, &session).await, "subscriber");

    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "canceled", "month")]);
    tell(&api, "cus_1").await;
    tell(&api, "cus_1").await;

    assert_eq!(plan(&api, &session).await, "free");
}

/// Deux annonces à la fois : celle qui a lu avant finit après, et n'écrase pas ce qui est plus neuf.
#[sqlx::test]
async fn a_slow_reading_does_not_undo_a_newer_one(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    let readings = || api.stripe.received(Method::GET, "/v1/subscriptions").len();
    let already = readings();
    api.stripe.next_reading_takes(Wait::from_millis(400));
    let before = tell(&api, "cus_1");
    let after = async {
        tokio::time::sleep(Wait::from_millis(150)).await;
        api.stripe
            .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
        tell(&api, "cus_1").await
    };

    let (before, after) = tokio::join!(before, after);

    assert_eq!((before, after), (StatusCode::OK, StatusCode::OK));
    assert_eq!(plan(&api, &session).await, "subscriber");
    assert_eq!(
        readings() - already,
        3,
        "the late one reads again: the newer one may have stopped on its way"
    );
}

#[sqlx::test]
async fn a_forged_old_or_altered_event_is_refused_before_it_is_read(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);
    let readings = api.stripe.received(Method::GET, "/v1/subscriptions").len();
    let now = OffsetDateTime::now_utc();
    let body = event("cus_1");
    let good = signature(WEBHOOK_SECRET, &body, now);
    let refused = [
        ("forged", body.clone(), signature("whsec_another", &body, now)),
        (
            "too old",
            body.clone(),
            signature(WEBHOOK_SECRET, &body, now - Duration::minutes(6)),
        ),
        (
            "from the future",
            body.clone(),
            signature(WEBHOOK_SECRET, &body, now + Duration::minutes(6)),
        ),
        ("altered", body.replace("cus_1", "cus_2"), good.clone()),
        ("without v1", body.clone(), good.replace("v1=", "v0=")),
        ("empty", body.clone(), String::new()),
        (
            "live",
            body.replace("false", "true"),
            signature(WEBHOOK_SECRET, &body.replace("false", "true"), now),
        ),
    ];
    for (why, body, signature) in refused {
        let answer = api.send(webhook(body, &signature)).await;
        assert_eq!(answer.status, StatusCode::BAD_REQUEST, "{why}");
    }
    assert_eq!(api.stripe.received(Method::GET, "/v1/subscriptions").len(), readings);
    assert_eq!(plan(&api, &session).await, "free");
}

/// Pendant sept jours après un changement de secret, Stripe signe deux fois.
#[sqlx::test]
async fn one_good_signature_among_several_is_enough(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let now = OffsetDateTime::now_utc();
    let body = event("cus_1");
    let other = signature("whsec_the_old_one", &body, now);
    let other = other.split(',').nth(1).unwrap();
    let good = signature(WEBHOOK_SECRET, &body, now);

    let answer = api
        .send(webhook(body, &good.replacen(",v1=", &format!(",{other},v1="), 1)))
        .await;

    assert_eq!(answer.status, StatusCode::OK);
}

#[sqlx::test]
async fn stripe_away_means_the_event_is_asked_again(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);

    api.stripe.goes_down(true);
    assert_eq!(tell(&api, "cus_1").await, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(
        checkout(&api, &session, "year").await.body["code"],
        "upstream_unavailable"
    );
    assert_eq!(plan(&api, &session).await, "free");

    api.stripe.goes_down(false);
    assert_eq!(tell(&api, "cus_1").await, StatusCode::OK);
    assert_eq!(plan(&api, &session).await, "subscriber");
    assert_eq!(
        tell(&api, "cus_of_somebody_else").await,
        StatusCode::OK,
        "not ours: nothing to ask again"
    );
}

/// Le paiement vient de passer, l'annonce n'est pas encore là : la page ne s'ouvre pas une seconde fois.
#[sqlx::test]
async fn who_already_pays_does_not_pay_twice(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    api.stripe
        .has_subscriptions(vec![subscription("cus_1", "active", "month")]);

    assert_eq!(checkout(&api, &session, "year").await.body["code"], "already_paid");
    assert_eq!(
        plan(&api, &session).await,
        "subscriber",
        "and the account is up to date"
    );
    assert_eq!(
        checkout(&api, &session, "lifetime").await.status,
        StatusCode::OK,
        "this one is worth more"
    );

    api.stripe.has_pages(vec![lifetime("cus_1", "paid", false)]);
    for offer in ["month", "lifetime"] {
        assert_eq!(
            checkout(&api, &session, offer).await.body["code"],
            "already_paid",
            "{offer}"
        );
    }
}

#[sqlx::test]
async fn the_hundred_places_are_counted_and_then_the_offer_closes(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let places = async || {
        let billing = api.call(Method::GET, "/v1/billing", Some(&session), None).await;
        billing.body["lifetime_left"].clone()
    };
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, place_taken_at) SELECT 'cus_x' || n, now() FROM generate_series(1, 99) n",
    )
    .await;
    assert_eq!(places().await, 1);
    sql(
        &pool,
        "INSERT INTO customers (stripe_id, place_taken_at) VALUES ('cus_x100', now())",
    )
    .await;

    assert_eq!(places().await, 0);
    assert_eq!(checkout(&api, &session, "lifetime").await.body["code"], "offer_closed");
    assert_eq!(checkout(&api, &session, "year").await.status, StatusCode::OK);
}

#[sqlx::test]
async fn the_portal_opens_for_a_customer_only(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = api.sign_in("camille@example.fr").await;
    let portal = || api.call(Method::POST, "/v1/billing/portal", Some(&session), None);
    assert_eq!(portal().await.status, StatusCode::NOT_FOUND);

    checkout(&api, &session, "year").await;

    assert_eq!(portal().await.body["url"], "https://billing.stripe.test/p");
    let asked = &api.stripe.received(Method::POST, "/v1/billing_portal/sessions")[0];
    assert_eq!(asked.field("customer"), Some("cus_1"));
    assert_eq!(count(&pool, "SELECT count(*) FROM customers").await, 1);
}

#[sqlx::test]
async fn paying_asks_for_a_session_and_an_offer_we_have(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let nobody = api
        .call(
            Method::POST,
            "/v1/billing/checkout",
            None,
            Some(json!({ "offer": "year" })),
        )
        .await;
    assert_eq!(nobody.status, StatusCode::UNAUTHORIZED);
    let session = api.sign_in("camille@example.fr").await;
    assert_eq!(checkout(&api, &session, "weekly").await.status, StatusCode::BAD_REQUEST);
    sql(&pool, "UPDATE accounts SET blocked_at = now()").await;
    assert_eq!(checkout(&api, &session, "year").await.body["code"], "account_blocked");
}

#[sqlx::test]
async fn the_pages_after_stripe_bring_back_to_the_app_and_give_nothing(pool: PgPool) {
    let api = Api::new(pool.clone()).await;
    let session = after_the_trial(&pool, &api).await;
    for path in ["/billing/done", "/billing/cancelled"] {
        let page = api.call(Method::GET, path, Some(&session), None).await;
        assert_eq!(page.status, StatusCode::OK, "{path}");
        assert!(
            String::from_utf8(page.raw).unwrap().contains("souffle://billing"),
            "{path}"
        );
    }
    assert_eq!(plan(&api, &session).await, "free");
}
