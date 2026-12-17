//! A local stand-in for Stripe: customers, prices, payment pages, and what a customer has, as the tests set it.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use axum::Router;
use axum::body::Bytes;
use axum::extract::State;
use axum::http::{HeaderMap, Method, StatusCode, Uri};
use axum::response::{IntoResponse, Response};
use hmac::{Hmac, KeyInit, Mac};
use serde_json::{Value, json};
use sha2::Sha256;
use time::{Duration, OffsetDateTime};

pub const KEY: &str = "sk_test_for_the_tests";
pub const WEBHOOK_SECRET: &str = "whsec_for_the_tests";

#[derive(Debug, Clone)]
pub struct Received {
    pub method: Method,
    pub path: String,
    pub headers: HeaderMap,
    /// The form of a POST, the query of a GET, decoded.
    pub fields: Vec<(String, String)>,
}

impl Received {
    pub fn field(&self, name: &str) -> Option<&str> {
        let field = self.fields.iter().find(|(key, _)| key == name);
        field.map(|(_, value)| value.as_str())
    }
}

/// The answer to the first request made under an `Idempotency-Key`.
struct Kept {
    /// What that request asked.
    asked: Vec<(String, String)>,
    status: StatusCode,
    answer: Option<Value>,
}

#[derive(Default)]
struct Shelf {
    received: Vec<Received>,
    customers: usize,
    subscriptions: Vec<Value>,
    /// Payment pages: paid, open or expired.
    pages: Vec<Value>,
    /// Bank disputes, by payment.
    disputes: Vec<Value>,
    is_down: bool,
    /// Invoices of a subscription beside its last one, by its id.
    invoices: Vec<(String, Value)>,
    /// What was given back of each payment of a subscription, in cents.
    refunded: HashMap<String, i64>,
    /// The answers kept by `Idempotency-Key`, errors included, as Stripe does for a day, each with the request it
    /// answered: the same key with another request is refused.
    kept_answers: HashMap<String, Kept>,
    /// Every refund made, the last one last.
    refunds: Vec<Value>,
    /// The refunds made from now on wait for money on the balance.
    refunds_wait: bool,
    /// Payments Stripe will not give back: all, or that one.
    refuses_refunds: bool,
    refuses_refund_of: Option<String>,
    /// The next refund is made, but its answer never arrives.
    loses_next_refund: bool,
    /// A refund that fails leaves the charge's `amount_refunded` as it was. Stripe lowers it (read in test mode,
    /// 2026-12-17): kept to show that a charge saying otherwise ends told, never silent.
    failed_refunds_stay_counted: bool,
    /// The next change of a subscription is made, but its answer never arrives.
    loses_next_change: bool,
    /// The next void of an invoice is made, but its answer never arrives.
    loses_next_void: bool,
    /// Invoices Stripe will not void.
    refuses_to_void: bool,
    /// The invoices of a subscription cannot be listed.
    fails_to_list_invoices: bool,
    /// The refunds of a payment are refused when listed: 400, for good.
    refuses_to_list_refunds: bool,
    /// The next lists of refunds get no answer (503), that many times.
    refund_lists_unanswered: usize,
    /// A payment Stripe refuses to show: 404, for good.
    hidden_payment: Option<String>,
    /// How many refunds a payment says of itself at most; the rest is in the list. All of them when `None`.
    most_refunds_with_a_payment: Option<usize>,
    /// That payment can be read that many times more, then no more.
    payment_reads_left: Option<(String, usize)>,
    coupons: Vec<Value>,
    /// Subscriptions Stripe will not stop.
    refuses_to_cancel: bool,
    /// A customer whose subscriptions cannot be read.
    trouble_with: Option<String>,
    /// How long opening a customer takes.
    slow_customer: Option<std::time::Duration>,
    /// How long the next reading of the subscriptions waits, once it has read them.
    slow_reading: Option<std::time::Duration>,
}

#[derive(Clone, Default)]
pub struct FakeStripe {
    shelf: Arc<Mutex<Shelf>>,
    base_url: String,
}

impl FakeStripe {
    pub async fn start() -> Self {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let fake = Self {
            base_url: format!("http://{}", listener.local_addr().unwrap()),
            ..Self::default()
        };
        let app = Router::new().fallback(answer).with_state(fake.clone());
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        fake
    }

    pub fn base_url(&self) -> String {
        self.base_url.clone()
    }

    pub fn received(&self, method: Method, path: &str) -> Vec<Received> {
        let shelf = self.shelf.lock().unwrap();
        let same = |request: &&Received| request.method == method && request.path == path;
        shelf.received.iter().filter(same).cloned().collect()
    }

    pub fn has_subscriptions(&self, subscriptions: Vec<Value>) {
        self.shelf.lock().unwrap().subscriptions = subscriptions;
    }

    pub fn has_pages(&self, pages: Vec<Value>) {
        self.shelf.lock().unwrap().pages = pages;
    }

    pub fn open_pages(&self) -> usize {
        let shelf = self.shelf.lock().unwrap();
        shelf.pages.iter().filter(|page| page["status"] == "open").count()
    }

    /// The bank took that payment back, or tries to.
    pub fn has_dispute(&self, payment: &str, status: &str) {
        self.has_dispute_of(payment, status, price_of(payment));
    }

    /// The same, for a part of the payment only.
    pub fn has_dispute_of(&self, payment: &str, status: &str, cents: i64) {
        self.shelf.lock().unwrap().disputes =
            vec![json!({ "id": "du_1", "payment_intent": payment, "status": status, "amount": cents })];
    }

    /// Given back by hand, in the dashboard.
    pub fn was_refunded(&self, payment: &str) {
        self.was_refunded_in_part(payment, price_of(payment));
    }

    /// By hand, an hour ago.
    pub fn was_refunded_in_part(&self, payment: &str, cents: i64) {
        self.refunded_by_hand(payment, cents, OffsetDateTime::now_utc() - Duration::hours(1));
    }

    /// By hand in the dashboard, at that time: a subscription's payment.
    pub fn refunded_by_hand(&self, payment: &str, cents: i64, made: OffsetDateTime) {
        let mut shelf = self.shelf.lock().unwrap();
        *shelf.refunded.entry(payment.to_owned()).or_default() += cents;
        let refund = json!({
            "id": format!("re_{}", shelf.refunds.len() + 1), "object": "refund", "amount": cents, "status": "succeeded",
            "payment_intent": payment, "created": made.unix_timestamp()
        });
        shelf.refunds.push(refund);
    }

    /// In cents.
    pub fn given_back(&self, payment: &str) -> i64 {
        self.shelf
            .lock()
            .unwrap()
            .refunded
            .get(payment)
            .copied()
            .unwrap_or_default()
    }

    /// An older invoice of that subscription, paid at that time.
    pub fn has_invoice(&self, subscription: &str, payment: &str, paid_at: OffsetDateTime) {
        let invoice = paid_invoice(payment, paid_at);
        self.shelf
            .lock()
            .unwrap()
            .invoices
            .push((subscription.to_owned(), invoice));
    }

    pub fn subscription(&self, id: &str) -> Value {
        let shelf = self.shelf.lock().unwrap();
        shelf.subscriptions.iter().find(|s| s["id"] == id).unwrap().clone()
    }

    pub fn has_coupon(&self, coupon: Value) {
        self.shelf.lock().unwrap().coupons.push(coupon);
    }

    pub fn refuses_refund_of(&self, payment: Option<&str>) {
        self.shelf.lock().unwrap().refuses_refund_of = payment.map(str::to_owned);
    }

    /// The refunds made from now on stay `pending`: the balance is short.
    pub fn refunds_wait(&self, waits: bool) {
        self.shelf.lock().unwrap().refunds_wait = waits;
    }

    /// What Stripe says of each refund of that payment, the last one first.
    pub fn refunds_of(&self, payment: &str) -> Vec<Value> {
        let shelf = self.shelf.lock().unwrap();
        let of = |refund: &&Value| refund["payment_intent"] == payment;
        shelf.refunds.iter().rev().filter(of).cloned().collect()
    }

    /// A refund that went through comes back: the card was closed. The money is ours again.
    pub fn refund_fails(&self, refund: &str) {
        let mut shelf = self.shelf.lock().unwrap();
        let found = shelf.refunds.iter_mut().find(|r| r["id"] == refund).unwrap();
        found["status"] = json!("failed");
        found["failure_reason"] = json!("expired_or_canceled_card");
        let (payment, cents) = (
            found["payment_intent"].as_str().unwrap().to_owned(),
            found["amount"].as_i64().unwrap(),
        );
        if shelf.failed_refunds_stay_counted {
            return;
        }
        match shelf
            .pages
            .iter_mut()
            .find(|page| page["payment_intent"]["id"] == payment.as_str())
        {
            Some(page) => {
                let charge = &mut page["payment_intent"]["latest_charge"];
                charge["refunded"] = json!(false);
                charge["amount_refunded"] = json!(charge["amount_refunded"].as_i64().unwrap() - cents);
            }
            None => *shelf.refunded.entry(payment).or_default() -= cents,
        }
    }

    /// A refund made by hand waits: the balance is short. Stripe counts it in what the charge gave back at once.
    pub fn refund_waits(&self, refund: &str) {
        let mut shelf = self.shelf.lock().unwrap();
        let found = shelf.refunds.iter_mut().find(|r| r["id"] == refund).unwrap();
        found["status"] = json!("pending");
    }

    /// The balance was filled: a refund that waited leaves.
    pub fn refund_leaves(&self, refund: &str) {
        let mut shelf = self.shelf.lock().unwrap();
        let found = shelf.refunds.iter_mut().find(|r| r["id"] == refund).unwrap();
        found["status"] = json!("succeeded");
    }

    pub fn keeps_failed_refunds_counted(&self) {
        self.shelf.lock().unwrap().failed_refunds_stay_counted = true;
    }

    pub fn loses_the_answer_of_the_next_refund(&self) {
        self.shelf.lock().unwrap().loses_next_refund = true;
    }

    pub fn loses_the_answer_of_the_next_change(&self) {
        self.shelf.lock().unwrap().loses_next_change = true;
    }

    pub fn loses_the_answer_of_the_next_void(&self) {
        self.shelf.lock().unwrap().loses_next_void = true;
    }

    pub fn refuses_to_void(&self, refuses: bool) {
        self.shelf.lock().unwrap().refuses_to_void = refuses;
    }

    pub fn refuses_to_list_refunds(&self, refuses: bool) {
        self.shelf.lock().unwrap().refuses_to_list_refunds = refuses;
    }

    /// The next lists of refunds get no answer, that many times.
    pub fn leaves_refund_lists_unanswered(&self, times: usize) {
        self.shelf.lock().unwrap().refund_lists_unanswered = times;
    }

    /// That payment cannot be read any more, for good: Stripe answers 404. `None` mends it.
    pub fn hides_payment(&self, payment: Option<&str>) {
        self.shelf.lock().unwrap().hidden_payment = payment.map(str::to_owned);
    }

    /// A payment says that many of its refunds at most, and that there are more.
    pub fn says_few_refunds_with_a_payment(&self, most: usize) {
        self.shelf.lock().unwrap().most_refunds_with_a_payment = Some(most);
    }

    pub fn fails_to_list_invoices(&self, fails: bool) {
        self.shelf.lock().unwrap().fails_to_list_invoices = fails;
    }

    /// That payment is read `reads` times more, then Stripe stops answering for it; `None` mends it.
    pub fn stops_answering_for_payment_after(&self, payment: Option<(&str, usize)>) {
        self.shelf.lock().unwrap().payment_reads_left = payment.map(|(id, reads)| (id.to_owned(), reads));
    }

    pub fn has_trouble_with(&self, customer: &str) {
        self.shelf.lock().unwrap().trouble_with = Some(customer.to_owned());
    }

    pub fn refuses_to_cancel(&self, refuses: bool) {
        self.shelf.lock().unwrap().refuses_to_cancel = refuses;
    }

    pub fn refuses_refunds(&self, refuses: bool) {
        self.shelf.lock().unwrap().refuses_refunds = refuses;
    }

    pub fn opening_a_customer_takes(&self, delay: std::time::Duration) {
        self.shelf.lock().unwrap().slow_customer = Some(delay);
    }

    pub fn goes_down(&self, is_down: bool) {
        self.shelf.lock().unwrap().is_down = is_down;
    }

    pub fn next_reading_takes(&self, delay: std::time::Duration) {
        self.shelf.lock().unwrap().slow_reading = Some(delay);
    }

    /// The reading `next_reading_takes` slows down has begun.
    pub fn is_being_read(&self) -> bool {
        self.shelf.lock().unwrap().slow_reading.is_none()
    }
}

/// What was paid, from the name of the payment: the prices of the real offers.
fn price_of(payment: &str) -> i64 {
    match payment {
        _ if payment.starts_with("pi_month") => 899,
        _ if payment.starts_with("pi_year") => 8_499,
        _ => 19_900,
    }
}

fn paid_invoice(payment: &str, paid_at: OffsetDateTime) -> Value {
    let interval = if payment.starts_with("pi_year") {
        "year"
    } else {
        "month"
    };
    json!({ "id": format!("in_of_{payment}"), "created": paid_at.unix_timestamp(), "billing_reason": "subscription_create",
        "lines": lines(paid_at, interval), "payments": { "object": "list", "data": [{
        "status": "paid", "payment": { "type": "payment_intent", "payment_intent": payment }
    }] } })
}

/// What an invoice of a subscription bills: one period of its price.
fn lines(begun: OffsetDateTime, interval: &str) -> Value {
    let days = if interval == "year" { 365 } else { 30 };
    json!({ "object": "list", "data": [{ "object": "line_item", "period": {
        "start": begun.unix_timestamp(), "end": (begun + Duration::days(days)).unix_timestamp()
    } }] })
}

/// The same subscription, stopped at Stripe at that time for the end of its period, and why Stripe says it was:
/// `cancellation_requested` (the portal, the dashboard, the API), `payment_disputed` or `payment_failed` (Stripe's own).
pub fn stopped_at_stripe(mut subscription: Value, at: OffsetDateTime, reason: &str) -> Value {
    subscription["cancel_at"] = subscription["items"]["data"][0]["current_period_end"].clone();
    subscription["canceled_at"] = json!(at.unix_timestamp());
    subscription["cancellation_details"] = json!({ "reason": reason });
    subscription
}

/// The same subscription, made long before: its last invoice is a plain renewal.
pub fn renewed(mut subscription: Value, made: OffsetDateTime) -> Value {
    subscription["created"] = json!(made.unix_timestamp());
    subscription["latest_invoice"]["billing_reason"] = json!("subscription_cycle");
    subscription
}

/// A subscription as Stripe describes it, its period begun ten days ago.
pub fn subscription(customer: &str, status: &str, interval: &str) -> Value {
    subscription_begun(
        customer,
        status,
        interval,
        OffsetDateTime::now_utc() - Duration::days(10),
    )
}

/// Made, invoiced and paid at that time, for one period.
pub fn subscription_begun(customer: &str, status: &str, interval: &str, begun: OffsetDateTime) -> Value {
    let days = if interval == "year" { 365 } else { 30 };
    json!({
        "id": format!("sub_{interval}"), "object": "subscription", "customer": customer, "status": status,
        "cancel_at": null, "cancel_at_period_end": false, "canceled_at": null, "cancellation_details": null,
        "created": begun.unix_timestamp(),
        "discounts": [], "metadata": {}, "schedule": null,
        "latest_invoice": { "id": format!("in_{interval}"), "created": begun.unix_timestamp(),
            "billing_reason": "subscription_create", "lines": lines(begun, interval),
            "payments": { "object": "list", "data": [{
            "status": if status == "active" { "paid" } else { "open" },
            "payment": { "type": "payment_intent", "payment_intent": format!("pi_{interval}") }
        }] } },
        "items": { "object": "list", "data": [{
            "current_period_start": begun.unix_timestamp(),
            "current_period_end": (begun + Duration::days(days)).unix_timestamp(),
            "price": { "id": format!("price_{interval}"), "recurring": { "interval": interval } }
        }] }
    })
}

/// A payment page for the lifetime offer, as Stripe lists it once completed.
pub fn lifetime(customer: &str, payment_status: &str, refunded: bool) -> Value {
    lifetime_paid(customer, payment_status, refunded, OffsetDateTime::now_utc())
}

pub fn lifetime_paid(customer: &str, payment_status: &str, refunded: bool, paid_at: OffsetDateTime) -> Value {
    let given_back = if refunded { 19_900 } else { 0 };
    json!({
        "id": format!("cs_{customer}"), "object": "checkout.session", "customer": customer, "mode": "payment",
        "status": "complete", "payment_status": payment_status, "created": paid_at.unix_timestamp(),
        "metadata": { "offer": "lifetime" },
        "payment_intent": { "id": format!("pi_{customer}"), "latest_charge": {
            "id": format!("ch_{customer}"), "created": paid_at.unix_timestamp(), "refunded": refunded, "disputed": false,
            "amount_captured": 19_900, "amount_refunded": given_back
        } }
    })
}

/// The same payment, once the bank disputes it: this stays true after the dispute ends.
pub fn disputed(mut page: Value) -> Value {
    page["payment_intent"]["latest_charge"]["disputed"] = json!(true);
    page
}

/// The `Stripe-Signature` of a body, signed at that time.
pub fn signature(secret: &str, body: &str, at: OffsetDateTime) -> String {
    let at = at.unix_timestamp();
    let mut mac = Hmac::<Sha256>::new_from_slice(secret.as_bytes()).unwrap();
    mac.update(format!("{at}.{body}").as_bytes());
    let signature = hex::encode(mac.finalize().into_bytes());
    format!("t={at},v1={signature},v0=ignored")
}

async fn answer(State(fake): State<FakeStripe>, method: Method, uri: Uri, headers: HeaderMap, body: Bytes) -> Response {
    let sent = match method {
        Method::POST => String::from_utf8(body.to_vec()).unwrap(),
        _ => uri.query().unwrap_or_default().to_owned(),
    };
    let request = Received {
        method: method.clone(),
        path: uri.path().to_owned(),
        headers,
        fields: decoded(&sent),
    };
    let (reply, delay, is_known) = {
        let mut shelf = fake.shelf.lock().unwrap();
        shelf.received.push(request.clone());
        let troubled = shelf.trouble_with.as_deref();
        if shelf.is_down || troubled.is_some_and(|customer| request.field("customer") == Some(customer)) {
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        }
        if shelf.refuses_to_cancel && method == Method::DELETE {
            return StatusCode::BAD_REQUEST.into_response();
        }
        if shelf.refuses_to_list_refunds && method == Method::GET && request.path == "/v1/refunds" {
            return StatusCode::BAD_REQUEST.into_response();
        }
        if shelf.refund_lists_unanswered > 0 && method == Method::GET && request.path == "/v1/refunds" {
            shelf.refund_lists_unanswered -= 1;
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        }
        let hidden = shelf.hidden_payment.as_deref();
        if hidden.is_some_and(|payment| request.path == format!("/v1/payment_intents/{payment}")) {
            return StatusCode::NOT_FOUND.into_response();
        }
        if shelf.fails_to_list_invoices && request.path == "/v1/invoices" {
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        }
        if let Some((payment, left)) = shelf.payment_reads_left.as_mut()
            && request.path == format!("/v1/payment_intents/{payment}")
        {
            if *left == 0 {
                return StatusCode::SERVICE_UNAVAILABLE.into_response();
            }
            *left -= 1;
        }
        let is_void = method == Method::POST && request.path.ends_with("/void");
        if is_void && shelf.refuses_to_void {
            return StatusCode::BAD_REQUEST.into_response();
        }
        let delay = match request.path.as_str() {
            "/v1/subscriptions" => shelf.slow_reading.take(),
            "/v1/customers" => shelf.slow_customer,
            // Between closing the old pages and opening a new one: long enough for two clicks to overlap.
            "/v1/prices" => Some(std::time::Duration::from_millis(30)),
            _ => None,
        };
        let key = request
            .headers
            .get("idempotency-key")
            .map(|key| key.to_str().unwrap().to_owned());
        if let Some(kept) = key.as_ref().and_then(|key| shelf.kept_answers.get(key)) {
            // Stripe compares the request with the first one made under the key, and refuses another one.
            if kept.asked != request.fields {
                return StatusCode::BAD_REQUEST.into_response();
            }
            return kept_answer(kept.status, kept.answer.clone());
        }
        let reply = reply(&mut shelf, &request);
        let mut status = match &reply {
            Some(_) => StatusCode::OK,
            None => StatusCode::BAD_REQUEST,
        };
        // The refund asked, not the list of refunds: the money left and nobody was told.
        let is_refund = method == Method::POST && request.path == "/v1/refunds";
        if is_refund && std::mem::take(&mut shelf.loses_next_refund) {
            status = StatusCode::SERVICE_UNAVAILABLE;
        }
        // Gardée même en erreur, 500 compris : la même clé redonne la même réponse.
        if let Some(key) = key {
            let (asked, answer) = (request.fields.clone(), reply.clone());
            shelf.kept_answers.insert(key, Kept { asked, status, answer });
        }
        let is_change = method == Method::POST && request.path.starts_with("/v1/subscriptions/");
        if is_change && std::mem::take(&mut shelf.loses_next_change) {
            status = StatusCode::SERVICE_UNAVAILABLE;
        }
        if is_void && reply.is_some() && std::mem::take(&mut shelf.loses_next_void) {
            status = StatusCode::SERVICE_UNAVAILABLE;
        }
        if status == StatusCode::SERVICE_UNAVAILABLE {
            return kept_answer(status, None);
        }
        let id = request.path.strip_prefix("/v1/subscriptions/").unwrap_or_default();
        let is_known = shelf.subscriptions.iter().any(|subscription| subscription["id"] == id);
        (reply, delay, is_known)
    };
    if let Some(delay) = delay {
        tokio::time::sleep(delay).await;
    }
    match reply {
        Some(reply) => axum::Json(reply).into_response(),
        // Peut-être 400 chez Stripe pour ce qui est déjà fini (non confirmé) : le serveur ne le redemande pas.
        None if method == Method::DELETE && is_known => StatusCode::BAD_REQUEST.into_response(),
        None if method == Method::DELETE => StatusCode::NOT_FOUND.into_response(),
        None if method == Method::GET && request.path.starts_with("/v1/coupons/") => {
            StatusCode::NOT_FOUND.into_response()
        }
        None => StatusCode::BAD_REQUEST.into_response(),
    }
}

fn kept_answer(status: StatusCode, kept: Option<Value>) -> Response {
    match kept.filter(|_| status.is_success()) {
        Some(answer) => axum::Json(answer).into_response(),
        None => status.into_response(),
    }
}

fn reply(shelf: &mut Shelf, request: &Received) -> Option<Value> {
    let of_customer = |objects: &[Value]| {
        let customer = request.field("customer");
        let status = request.field("status").filter(|status| *status != "all");
        let same =
            |object: &&Value| object["customer"].as_str() == customer && status.is_none_or(|s| object["status"] == s);
        json!({ "object": "list", "has_more": false, "data": objects.iter().filter(same).collect::<Vec<_>>() })
    };
    // Stripe gives an id where an object was not asked for.
    let expands = |path: &str| {
        let is_asked = |(name, value): &(String, String)| name.starts_with("expand[") && value == path;
        request.fields.iter().any(is_asked)
    };
    match (&request.method, request.path.as_str()) {
        (&Method::POST, "/v1/customers") => {
            shelf.customers += 1;
            Some(json!({ "id": format!("cus_{}", shelf.customers), "object": "customer" }))
        }
        (&Method::GET, "/v1/subscriptions") => {
            let mut list = of_customer(&shelf.subscriptions);
            if !expands("data.latest_invoice.payments") {
                each(&mut list, |subscription| subscription["latest_invoice"] = json!("in_1"));
            }
            Some(list)
        }
        (&Method::GET, "/v1/checkout/sessions") => {
            let mut list = of_customer(&shelf.pages);
            if !expands("data.payment_intent.latest_charge") {
                each(&mut list, |page| page["payment_intent"] = json!("pi_1"));
            }
            Some(list)
        }
        (&Method::GET, "/v1/prices") => {
            let key = request.field("lookup_keys[0]")?;
            Some(json!({ "object": "list", "data": [{ "id": format!("price_of_{key}") }] }))
        }
        (&Method::POST, "/v1/checkout/sessions") => {
            let id = format!("cs_{}", shelf.pages.len() + 1);
            let url = format!("https://checkout.stripe.test/{id}");
            let page = json!({ "id": id, "customer": request.field("customer"), "status": "open", "url": url });
            shelf.pages.push(page.clone());
            Some(page)
        }
        (&Method::POST, "/v1/billing_portal/sessions") => Some(json!({ "url": "https://billing.stripe.test/p" })),
        (&Method::GET, "/v1/disputes") => {
            let of_payment = |dispute: &&Value| dispute["payment_intent"].as_str() == request.field("payment_intent");
            let disputes: Vec<_> = shelf.disputes.iter().filter(of_payment).collect();
            Some(json!({ "object": "list", "data": disputes }))
        }
        (&Method::GET, "/v1/invoices") => {
            let id = request.field("subscription")?;
            let status = request.field("status");
            if status == Some("paid") {
                assert!(expands("data.payments"), "Stripe leaves the payments out otherwise");
            }
            let last = shelf.subscriptions.iter().find(|s| s["id"] == id)?["latest_invoice"].clone();
            let older = shelf
                .invoices
                .iter()
                .filter(|(of, _)| of == id)
                .map(|(_, invoice)| invoice);
            let invoices: Vec<Value> = std::iter::once(&last)
                .chain(older)
                .map(with_status)
                .filter(|invoice| status.is_none_or(|status| invoice["status"] == status))
                .collect();
            Some(json!({ "object": "list", "data": invoices }))
        }
        (&Method::POST, path) if path.starts_with("/v1/invoices/") => {
            let id = path.strip_prefix("/v1/invoices/")?.strip_suffix("/void")?;
            let subscription = shelf
                .subscriptions
                .iter_mut()
                .find(|s| s["latest_invoice"]["id"] == id)?;
            let invoice = &mut subscription["latest_invoice"];
            // Stripe only voids what is open or uncollectible.
            if !matches!(with_status(invoice)["status"].as_str(), Some("open" | "uncollectible")) {
                return None;
            }
            invoice["status"] = json!("void");
            Some(invoice.clone())
        }
        (&Method::GET, "/v1/refunds") => {
            let payment = request.field("payment_intent")?;
            let of = |refund: &&Value| refund["payment_intent"] == payment;
            let refunds: Vec<&Value> = shelf.refunds.iter().rev().filter(of).collect();
            Some(json!({ "object": "list", "has_more": false, "data": refunds }))
        }
        (&Method::GET, path) if path.starts_with("/v1/refunds/") => {
            let id = path.strip_prefix("/v1/refunds/")?;
            shelf.refunds.iter().find(|refund| refund["id"] == id).cloned()
        }
        (&Method::GET, path) if path.starts_with("/v1/coupons/") => {
            let id = path.strip_prefix("/v1/coupons/")?;
            shelf.coupons.iter().find(|coupon| coupon["id"] == id).cloned()
        }
        (&Method::GET, path) => {
            let payment = path.strip_prefix("/v1/payment_intents/")?;
            let (customer, mut charge) = charge_of(shelf, payment)?;
            // Not said unless asked for, and then with what is left of the payment, in the same answer.
            if expands("latest_charge.refunds") {
                charge["refunds"] = refunds_with_a_payment(shelf, payment);
            }
            let charge = if expands("latest_charge") {
                charge
            } else {
                json!("ch_1")
            };
            Some(json!({ "id": payment, "customer": customer, "latest_charge": charge }))
        }
        (&Method::POST, "/v1/refunds") => {
            let payment = request.field("payment_intent")?;
            let (_, charge) = charge_of(shelf, payment)?;
            // What the bank gave back after a dispute is not ours to give a second time.
            let is_lost = |dispute: &&Value| dispute["payment_intent"] == payment && dispute["status"] == "lost";
            let lost: i64 = shelf
                .disputes
                .iter()
                .filter(is_lost)
                .filter_map(|d| d["amount"].as_i64())
                .sum();
            let left = charge["amount_captured"].as_i64()? - charge["amount_refunded"].as_i64()? - lost;
            // What is asked, or what is left; never more than what is left.
            let asked = request.field("amount").map(|amount| amount.parse::<i64>().unwrap());
            if shelf.refuses_refunds || shelf.refuses_refund_of.as_deref() == Some(payment) || left <= 0 {
                return None;
            }
            if asked.is_some_and(|asked| asked > left || asked <= 0) {
                return None;
            }
            let left = asked.unwrap_or(left);
            match shelf
                .pages
                .iter_mut()
                .find(|page| page["payment_intent"]["id"] == payment)
            {
                Some(page) => {
                    let charge = &mut page["payment_intent"]["latest_charge"];
                    let given = charge["amount_refunded"].as_i64()? + left;
                    charge["refunded"] = json!(given == charge["amount_captured"].as_i64()?);
                    charge["amount_refunded"] = json!(given);
                }
                None => *shelf.refunded.entry(payment.to_owned()).or_default() += left,
            }
            let status = if shelf.refunds_wait { "pending" } else { "succeeded" };
            let mut refund = json!({
                "id": format!("re_{}", shelf.refunds.len() + 1), "object": "refund", "amount": left, "status": status,
                "payment_intent": payment, "created": OffsetDateTime::now_utc().unix_timestamp(), "metadata": {}
            });
            note_metadata(&mut refund, request);
            shelf.refunds.push(refund.clone());
            Some(refund)
        }
        (&Method::POST, "/v1/coupons") => {
            let id = request.field("id")?;
            if shelf.coupons.iter().any(|coupon| coupon["id"] == id) {
                return None;
            }
            let number = |name: &str| request.field(name).and_then(|value| value.parse::<i64>().ok());
            let coupon = json!({
                "id": id, "amount_off": number("amount_off"), "currency": request.field("currency"),
                "duration": request.field("duration"), "duration_in_months": number("duration_in_months"), "valid": true
            });
            shelf.coupons.push(coupon.clone());
            Some(coupon)
        }
        (&Method::DELETE, path) => {
            let id = path.strip_prefix("/v1/subscriptions/")?;
            let is_running =
                |subscription: &&mut Value| subscription["id"] == id && subscription["status"] != "canceled";
            let subscription = shelf.subscriptions.iter_mut().find(is_running)?;
            subscription["status"] = json!("canceled");
            Some(subscription.clone())
        }
        (&Method::POST, path) if path.starts_with("/v1/subscription_schedules/") => {
            let id = path
                .strip_prefix("/v1/subscription_schedules/")?
                .strip_suffix("/release")?;
            let subscription = shelf.subscriptions.iter_mut().find(|s| s["schedule"] == id)?;
            subscription["schedule"] = Value::Null;
            Some(json!({ "id": id, "status": "released" }))
        }
        (&Method::POST, path) if path.starts_with("/v1/subscriptions/") => {
            let id = path.strip_prefix("/v1/subscriptions/")?;
            let coupons = &shelf.coupons;
            let subscription = shelf.subscriptions.iter_mut().find(|s| s["id"] == id)?;
            change(subscription, coupons, request)
        }
        (&Method::POST, path) => {
            let id = path.strip_prefix("/v1/checkout/sessions/")?.strip_suffix("/expire")?;
            // Stripe refuses to close what is paid or already closed.
            let is_open = |page: &&mut Value| page["id"] == id && page["status"] == "open";
            let page = shelf.pages.iter_mut().find(is_open)?;
            page["status"] = json!("expired");
            Some(page.clone())
        }
        _ => None,
    }
}

/// `POST /v1/subscriptions/{id}`, with what Stripe refuses: one that is over, one that a schedule holds, a coupon it
/// does not have.
fn change(subscription: &mut Value, coupons: &[Value], request: &Received) -> Option<Value> {
    if subscription["status"] == "canceled" || !subscription["schedule"].is_null() {
        return None;
    }
    match request.field("cancel_at_period_end") {
        Some("true") => {
            subscription["cancel_at"] = subscription["items"]["data"][0]["current_period_end"].clone();
            subscription["cancel_at_period_end"] = json!(true);
            subscription["canceled_at"] = json!(OffsetDateTime::now_utc().unix_timestamp());
            subscription["cancellation_details"] = json!({ "reason": "cancellation_requested" });
        }
        // Only undoes what it did: a date set by the portal stays.
        Some("false") if subscription["cancel_at_period_end"] == true => {
            subscription["cancel_at"] = Value::Null;
            subscription["cancel_at_period_end"] = json!(false);
        }
        _ => {}
    }
    if request.field("cancel_at") == Some("") {
        subscription["cancel_at"] = Value::Null;
    }
    if let Some(id) = request.field("discounts[0][coupon]") {
        coupons.iter().find(|coupon| coupon["id"] == id)?;
        subscription["discounts"] = json!(["di_1"]);
    }
    note_metadata(subscription, request);
    Some(subscription.clone())
}

/// What the request says of the object's metadata, kept on it.
fn note_metadata(object: &mut Value, request: &Received) {
    for (name, value) in &request.fields {
        if let Some(key) = name.strip_prefix("metadata[").and_then(|name| name.strip_suffix(']')) {
            object["metadata"][key] = json!(value);
        }
    }
}

/// The refunds of a payment as its charge says them when asked: the last one first, a first page only when there are
/// more than Stripe says at once.
fn refunds_with_a_payment(shelf: &Shelf, payment: &str) -> Value {
    let of = |refund: &&Value| refund["payment_intent"] == payment;
    let all: Vec<&Value> = shelf.refunds.iter().rev().filter(of).collect();
    let most = shelf.most_refunds_with_a_payment.unwrap_or(all.len());
    json!({ "object": "list", "has_more": all.len() > most, "data": all.iter().take(most).collect::<Vec<_>>() })
}

/// Whose payment it is, and its charge.
fn charge_of(shelf: &Shelf, payment: &str) -> Option<(Value, Value)> {
    if let Some(page) = shelf.pages.iter().find(|page| page["payment_intent"]["id"] == payment) {
        return Some((
            page["customer"].clone(),
            page["payment_intent"]["latest_charge"].clone(),
        ));
    }
    let older = shelf
        .invoices
        .iter()
        .find(|(_, invoice)| is_paid_with(invoice, payment));
    let subscription = shelf.subscriptions.iter().find(|subscription| {
        is_paid_with(&subscription["latest_invoice"], payment)
            || older.is_some_and(|(of, _)| subscription["id"] == of.as_str())
    })?;
    let invoice = older.map_or(&subscription["latest_invoice"], |(_, invoice)| invoice);
    let given_back = shelf.refunded.get(payment).copied().unwrap_or_default();
    let charge = json!({
        "id": "ch_1", "created": invoice["created"], "refunded": given_back == price_of(payment),
        "amount_captured": price_of(payment), "amount_refunded": given_back,
        "disputed": shelf.disputes.iter().any(|dispute| dispute["payment_intent"] == payment),
    });
    Some((subscription["customer"].clone(), charge))
}

/// An invoice as Stripe lists it: paid or open as its payment went, unless it was voided.
fn with_status(invoice: &Value) -> Value {
    let mut invoice = invoice.clone();
    if invoice["status"].is_null() {
        let paid = invoice["payments"]["data"][0]["status"] == "paid";
        invoice["status"] = json!(if paid { "paid" } else { "open" });
    }
    invoice
}

/// The status of the last invoice of that subscription.
pub fn last_invoice_status(fake: &FakeStripe, subscription: &str) -> Value {
    with_status(&fake.subscription(subscription)["latest_invoice"])["status"].clone()
}

fn each(list: &mut Value, change: impl Fn(&mut Value)) {
    list["data"].as_array_mut().unwrap().iter_mut().for_each(change);
}

fn is_paid_with(invoice: &Value, payment: &str) -> bool {
    invoice["payments"]["data"][0]["payment"]["payment_intent"] == payment
}

fn decoded(form: &str) -> Vec<(String, String)> {
    let url = reqwest::Url::parse(&format!("http://form/?{form}")).unwrap();
    url.query_pairs()
        .map(|(key, value)| (key.into_owned(), value.into_owned()))
        .collect()
}
