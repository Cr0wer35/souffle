//! The calls to Stripe, and the part of its answers we read.

use std::collections::HashMap;
use std::time::Duration;

use serde::Deserialize;
use serde::de::DeserializeOwned;

use super::error::StripeFailure;
use super::offer::Offer;

/// The shape of the answers stays the one read here until this line changes.
const API_VERSION: &str = "2026-11-18.endive";
/// More than one customer will ever have: a second page of a list is never read.
const MOST: &str = "100";

/// No `Debug`: a stray `{:?}` would print it.
pub struct SecretKey(String);

impl SecretKey {
    /// `None` for a live key. Opening real payments is a change of this code, decided as such, not a setting.
    pub fn for_tests(key: String) -> Option<Self> {
        (key.starts_with("sk_test_") || key.starts_with("rk_test_")).then_some(Self(key))
    }
}

pub struct Stripe {
    client: reqwest::Client,
    base_url: String,
    key: Option<SecretKey>,
}

pub struct Return<'a> {
    pub success_url: &'a str,
    pub cancel_url: &'a str,
}

impl Stripe {
    pub fn new(base_url: String, key: Option<SecretKey>) -> Result<Self, reqwest::Error> {
        let client = reqwest::Client::builder().timeout(Duration::from_secs(10)).build()?;
        Ok(Self { client, base_url, key })
    }

    pub fn is_open(&self) -> bool {
        self.key.is_some()
    }

    /// `account` is our random id: it finds the account back from Stripe's dashboard.
    pub async fn open_customer(&self, email: &str, account: &str) -> Result<String, StripeFailure> {
        let form = [("email", email), ("metadata[account]", account)];
        let customer: Object = self.post("/v1/customers", &form).await?;
        Ok(customer.id)
    }

    pub async fn subscriptions(&self, customer: &str) -> Result<Vec<Subscription>, StripeFailure> {
        let query = [("customer", customer), ("status", "all"), ("limit", MOST)];
        let list: List<Subscription> = self.get("/v1/subscriptions", &query).await?;
        Ok(list.data)
    }

    /// The payment pages that went to their end, with what became of the money.
    pub async fn completed_pages(&self, customer: &str) -> Result<Vec<CompletedPage>, StripeFailure> {
        let query = [
            ("customer", customer),
            ("status", "complete"),
            ("limit", MOST),
            ("expand[0]", "data.payment_intent.latest_charge"),
        ];
        let list: List<CompletedPage> = self.get("/v1/checkout/sessions", &query).await?;
        Ok(list.data)
    }

    pub async fn open_pages(&self, customer: &str) -> Result<Vec<String>, StripeFailure> {
        let query = [("customer", customer), ("status", "open"), ("limit", MOST)];
        let list: List<Object> = self.get("/v1/checkout/sessions", &query).await?;
        Ok(list.data.into_iter().map(|page| page.id).collect())
    }

    pub async fn close_page(&self, page: &str) -> Result<(), StripeFailure> {
        let _: Object = self.post(&format!("/v1/checkout/sessions/{page}/expire"), &[]).await?;
        Ok(())
    }

    /// At once. What is already paid is not given back by itself.
    pub async fn cancel(&self, subscription: &str) -> Result<(), StripeFailure> {
        let url = format!("{}/v1/subscriptions/{subscription}", self.base_url);
        let _: Object = self.answer(self.client.delete(url)).await?;
        Ok(())
    }

    /// The whole payment, once however many times it is asked.
    pub async fn refund(&self, payment: &str) -> Result<(), StripeFailure> {
        let request = self.client.post(format!("{}/v1/refunds", self.base_url));
        let request = request.header("Idempotency-Key", format!("refund-{payment}"));
        let _: Object = self.answer(request.form(&[("payment_intent", payment)])).await?;
        Ok(())
    }

    /// The address of a payment page for one offer.
    pub async fn payment_page(&self, customer: &str, offer: Offer, back: Return<'_>) -> Result<String, StripeFailure> {
        let price = self.price(offer).await?;
        let form = [
            ("mode", offer.mode()),
            ("customer", customer),
            ("line_items[0][price]", &price),
            ("line_items[0][quantity]", "1"),
            ("metadata[offer]", offer.as_str()),
            ("locale", "fr"),
            ("success_url", back.success_url),
            ("cancel_url", back.cancel_url),
        ];
        let page: Page = self.post("/v1/checkout/sessions", &form).await?;
        Ok(page.url)
    }

    /// Stripe's own page for the card, the invoices and the end of a subscription.
    pub async fn portal(&self, customer: &str, return_url: &str) -> Result<String, StripeFailure> {
        let form = [("customer", customer), ("return_url", return_url), ("locale", "fr")];
        let page: Page = self.post("/v1/billing_portal/sessions", &form).await?;
        Ok(page.url)
    }

    async fn price(&self, offer: Offer) -> Result<String, StripeFailure> {
        let query = [("lookup_keys[0]", offer.lookup_key()), ("active", "true")];
        let list: List<Object> = self.get("/v1/prices", &query).await?;
        let price = list.data.into_iter().next();
        Ok(price.ok_or(StripeFailure::MissingPrice(offer.lookup_key()))?.id)
    }

    async fn get<T: DeserializeOwned>(&self, path: &str, query: &[(&str, &str)]) -> Result<T, StripeFailure> {
        self.answer(self.client.get(format!("{}{path}", self.base_url)).query(query))
            .await
    }

    async fn post<T: DeserializeOwned>(&self, path: &str, form: &[(&str, &str)]) -> Result<T, StripeFailure> {
        self.answer(self.client.post(format!("{}{path}", self.base_url)).form(form))
            .await
    }

    async fn answer<T: DeserializeOwned>(&self, request: reqwest::RequestBuilder) -> Result<T, StripeFailure> {
        let key = self.key.as_ref().ok_or(StripeFailure::MissingKey)?;
        let request = request.bearer_auth(&key.0).header("Stripe-Version", API_VERSION);
        let response = request.send().await.map_err(|_| StripeFailure::Unreachable)?;
        let status = response.status();
        if !status.is_success() {
            return Err(StripeFailure::Refused(status));
        }
        response.json().await.map_err(|_| StripeFailure::Unreadable)
    }
}

#[derive(Deserialize)]
struct List<T> {
    data: Vec<T>,
}

#[derive(Deserialize)]
struct Object {
    id: String,
}

#[derive(Deserialize)]
struct Page {
    url: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Subscription {
    pub id: String,
    /// Text: Stripe may add some, which then give nothing.
    pub status: String,
    /// Set when it stops by itself, now or at the end of what is paid.
    pub cancel_at: Option<i64>,
    items: Items,
}

impl Subscription {
    /// Nothing will be taken any more.
    pub fn is_over(&self) -> bool {
        matches!(self.status.as_str(), "canceled" | "incomplete_expired")
    }

    /// Ours has one item.
    pub fn item(&self) -> Option<&Item> {
        self.items.data.first()
    }

    #[cfg(test)]
    pub fn with(status: &str, cancel_at: Option<i64>, item: Item) -> Self {
        Self {
            id: "sub_1".to_owned(),
            status: status.to_owned(),
            cancel_at,
            items: Items { data: vec![item] },
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
struct Items {
    data: Vec<Item>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Item {
    pub current_period_start: i64,
    pub current_period_end: i64,
    pub price: Price,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Price {
    pub recurring: Option<Recurring>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Recurring {
    pub interval: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CompletedPage {
    pub created: i64,
    pub payment_status: String,
    #[serde(default)]
    pub metadata: HashMap<String, String>,
    /// `None` for a subscription.
    pub payment_intent: Option<PaymentIntent>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct PaymentIntent {
    pub id: String,
    pub latest_charge: Option<Charge>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Charge {
    /// All of it.
    pub refunded: bool,
}

#[cfg(test)]
mod tests {
    use super::SecretKey;

    #[test]
    fn a_key_that_takes_real_money_is_refused() {
        let accepted = |key: &str| SecretKey::for_tests(key.to_owned()).is_some();
        assert!(accepted("sk_test_1") && accepted("rk_test_1"));
        for key in ["sk_live_1", "rk_live_1", "pk_test_1", "whsec_1", ""] {
            assert!(!accepted(key), "{key}");
        }
    }
}
