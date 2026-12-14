//! A local stand-in for Stripe: customers, prices, payment pages, and what a customer has, as the tests set it.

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
    /// Payments Stripe will not give back.
    refuses_refunds: bool,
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
        self.shelf.lock().unwrap().disputes =
            vec![json!({ "id": "du_1", "payment_intent": payment, "status": status })];
    }

    pub fn refuses_refunds(&self) {
        self.shelf.lock().unwrap().refuses_refunds = true;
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
}

/// A subscription as Stripe describes it, its period begun ten days ago.
pub fn subscription(customer: &str, status: &str, interval: &str) -> Value {
    let begun = OffsetDateTime::now_utc() - Duration::days(10);
    json!({
        "id": format!("sub_{interval}"), "object": "subscription", "customer": customer, "status": status,
        "cancel_at": null, "created": begun.unix_timestamp(),
        "latest_invoice": { "id": format!("in_{interval}"), "payments": { "object": "list", "data": [{
            "status": if status == "active" { "paid" } else { "open" },
            "payment": { "type": "payment_intent", "payment_intent": format!("pi_{interval}") }
        }] } },
        "items": { "object": "list", "data": [{
            "current_period_start": begun.unix_timestamp(),
            "current_period_end": (begun + Duration::days(30)).unix_timestamp(),
            "price": { "id": format!("price_{interval}"), "recurring": { "interval": interval } }
        }] }
    })
}

/// A payment page for the lifetime offer, as Stripe lists it once completed.
pub fn lifetime(customer: &str, payment_status: &str, refunded: bool) -> Value {
    json!({
        "id": format!("cs_{customer}"), "object": "checkout.session", "customer": customer, "mode": "payment",
        "status": "complete", "payment_status": payment_status, "created": OffsetDateTime::now_utc().unix_timestamp(),
        "metadata": { "offer": "lifetime" },
        "payment_intent": { "id": format!("pi_{customer}"), "latest_charge": { "id": format!("ch_{customer}"), "refunded": refunded, "disputed": false } }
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
    let (reply, delay) = {
        let mut shelf = fake.shelf.lock().unwrap();
        shelf.received.push(request.clone());
        if shelf.is_down {
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        }
        let delay = match request.path.as_str() {
            "/v1/subscriptions" => shelf.slow_reading.take(),
            "/v1/customers" => shelf.slow_customer,
            // Between closing the old pages and opening a new one: long enough for two clicks to overlap.
            "/v1/prices" => Some(std::time::Duration::from_millis(30)),
            _ => None,
        };
        (reply(&mut shelf, &request), delay)
    };
    if let Some(delay) = delay {
        tokio::time::sleep(delay).await;
    }
    match reply {
        Some(reply) => axum::Json(reply).into_response(),
        None => StatusCode::BAD_REQUEST.into_response(),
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
    match (&request.method, request.path.as_str()) {
        (&Method::POST, "/v1/customers") => {
            shelf.customers += 1;
            Some(json!({ "id": format!("cus_{}", shelf.customers), "object": "customer" }))
        }
        (&Method::GET, "/v1/subscriptions") => Some(of_customer(&shelf.subscriptions)),
        (&Method::GET, "/v1/checkout/sessions") => Some(of_customer(&shelf.pages)),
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
        (&Method::GET, path) => {
            let payment = path.strip_prefix("/v1/payment_intents/")?;
            let page = shelf
                .pages
                .iter()
                .find(|page| page["payment_intent"]["id"] == payment)?;
            Some(json!({ "id": payment, "customer": page["customer"] }))
        }
        (&Method::POST, "/v1/refunds") => {
            if shelf.refuses_refunds {
                return None;
            }
            let payment = request.field("payment_intent")?;
            if shelf
                .subscriptions
                .iter()
                .any(|subscription| of_payment(subscription, payment))
            {
                return Some(json!({ "id": "re_1" }));
            }
            let page = shelf
                .pages
                .iter_mut()
                .find(|page| page["payment_intent"]["id"] == payment)?;
            page["payment_intent"]["latest_charge"]["refunded"] = json!(true);
            Some(json!({ "id": "re_1" }))
        }
        (&Method::DELETE, path) => {
            let id = path.strip_prefix("/v1/subscriptions/")?;
            let is_running =
                |subscription: &&mut Value| subscription["id"] == id && subscription["status"] != "canceled";
            let subscription = shelf.subscriptions.iter_mut().find(is_running)?;
            subscription["status"] = json!("canceled");
            Some(subscription.clone())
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

fn of_payment(subscription: &Value, payment: &str) -> bool {
    subscription["latest_invoice"]["payments"]["data"][0]["payment"]["payment_intent"] == payment
}

fn decoded(form: &str) -> Vec<(String, String)> {
    let url = reqwest::Url::parse(&format!("http://form/?{form}")).unwrap();
    url.query_pairs()
        .map(|(key, value)| (key.into_owned(), value.into_owned()))
        .collect()
}
