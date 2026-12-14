//! The calls to Stripe, and the part of its answers we read.

use std::collections::HashMap;
use std::time::Duration;

use reqwest::StatusCode;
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

    /// `account` is our random id: it finds the account back from Stripe's dashboard. Asked twice, one customer.
    pub async fn open_customer(&self, email: &str, account: &str) -> Result<String, StripeFailure> {
        let form = [("email", email), ("metadata[account]", account)];
        let request = self.client.post(format!("{}/v1/customers", self.base_url));
        let request = request.header("Idempotency-Key", format!("customer-{account}"));
        let customer: Object = self.answer(request.form(&form)).await?;
        Ok(customer.id)
    }

    pub async fn subscriptions(&self, customer: &str) -> Result<Vec<Subscription>, StripeFailure> {
        let query = [
            ("customer", customer),
            ("status", "all"),
            ("limit", MOST),
            ("expand[0]", "data.latest_invoice.payments"),
        ];
        let list: List<Subscription> = self.get("/v1/subscriptions", &query).await?;
        Ok(list.data)
    }

    /// The same, with what became of their last payment: Stripe leaves a subscription active when it is given back.
    pub async fn subscriptions_and_money(&self, customer: &str) -> Result<Vec<Subscription>, StripeFailure> {
        let mut subscriptions = self.subscriptions(customer).await?;
        for subscription in &mut subscriptions {
            if subscription.is_over() {
                continue;
            }
            if let Some(payment) = subscription.last_payment() {
                subscription.money = self.money(payment).await?;
            }
        }
        Ok(subscriptions)
    }

    async fn money(&self, payment: &str) -> Result<Money, StripeFailure> {
        let path = format!("/v1/payment_intents/{payment}");
        let payment: PaymentIntent = self.get(&path, &[("expand[0]", "latest_charge")]).await?;
        Ok(match payment.latest_charge {
            Some(charge) if charge.refunded => Money::GivenBack,
            Some(charge) if charge.disputed && self.bank_took_back(&payment.id).await? => Money::TakenBack,
            _ => Money::Kept,
        })
    }

    /// The payment pages that went to their end, with what became of the money.
    pub async fn completed_pages(&self, customer: &str) -> Result<Vec<CompletedPage>, StripeFailure> {
        let query = [
            ("customer", customer),
            ("status", "complete"),
            ("limit", MOST),
            ("expand[0]", "data.payment_intent.latest_charge"),
        ];
        let mut list: List<CompletedPage> = self.get("/v1/checkout/sessions", &query).await?;
        for page in &mut list.data {
            if let Some(payment) = page.disputed_payment() {
                page.taken_back = self.bank_took_back(&payment).await?;
            }
        }
        Ok(list.data)
    }

    /// Open or lost. Won, or a question from the bank that moved no money, leaves what was bought.
    async fn bank_took_back(&self, payment: &str) -> Result<bool, StripeFailure> {
        let query = [("payment_intent", payment), ("limit", MOST)];
        let list: List<Dispute> = self.get("/v1/disputes", &query).await?;
        let left = |status: &str| matches!(status, "won" | "prevented") || status.starts_with("warning_");
        Ok(list.data.iter().any(|dispute| !left(&dispute.status)))
    }

    /// Whose payment it is: a dispute only names the payment.
    pub async fn customer_of(&self, payment: &str) -> Result<Option<String>, StripeFailure> {
        let payment: Payer = self.get(&format!("/v1/payment_intents/{payment}"), &[]).await?;
        Ok(payment.customer)
    }

    pub async fn open_pages(&self, customer: &str) -> Result<Vec<String>, StripeFailure> {
        let query = [("customer", customer), ("status", "open"), ("limit", MOST)];
        let list: List<Object> = self.get("/v1/checkout/sessions", &query).await?;
        Ok(list.data.into_iter().map(|page| page.id).collect())
    }

    /// Nobody can pay it any more. Stripe refuses to close one that was just paid: closed all the same.
    pub async fn close_page(&self, page: &str) -> Result<(), StripeFailure> {
        let answer: Result<Object, _> = self.post(&format!("/v1/checkout/sessions/{page}/expire"), &[]).await;
        match answer {
            Err(StripeFailure::Refused(status)) if StripeFailure::is_final(status) => Ok(()),
            answer => answer.map(|_| ()),
        }
    }

    /// At once. What is already paid is not given back by itself. One that is already over is not found: done.
    pub async fn cancel(&self, subscription: &str) -> Result<(), StripeFailure> {
        let url = format!("{}/v1/subscriptions/{subscription}", self.base_url);
        match self.answer::<Object>(self.client.delete(url)).await {
            Err(StripeFailure::Refused(StatusCode::NOT_FOUND)) => Ok(()),
            answer => answer.map(|_| ()),
        }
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
            // Apple Pay et Google Pay compris. Le reste (Klarna, Kakao Pay…) est ouvert d'office chez Stripe.
            ("allowed_payment_method_types[0]", "card"),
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

#[derive(Debug, Clone, Deserialize)]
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

#[derive(Deserialize)]
struct Payer {
    customer: Option<String>,
}

#[derive(Deserialize)]
struct Dispute {
    status: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Subscription {
    pub id: String,
    /// Text: Stripe may add some, which then give nothing.
    pub status: String,
    /// Set when it stops by itself, now or at the end of what is paid.
    pub cancel_at: Option<i64>,
    items: List<Item>,
    latest_invoice: Option<Invoice>,
    /// Known after `Stripe::subscriptions_and_money`.
    #[serde(skip)]
    pub money: Money,
}

/// Where the last payment of a subscription is.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Money {
    #[default]
    Kept,
    /// All of it, by hand or by us.
    GivenBack,
    /// By the bank, after a dispute.
    TakenBack,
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

    /// The payment of its last invoice, if it went through.
    pub fn last_payment(&self) -> Option<&str> {
        let payments = self.latest_invoice.as_ref()?.payments.as_ref()?;
        let paid = payments.data.iter().find(|payment| payment.status == "paid")?;
        paid.payment.payment_intent.as_deref()
    }

    /// When its last invoice was made: before the first one is paid, or at each renewal.
    pub fn last_invoiced_at(&self) -> Option<i64> {
        Some(self.latest_invoice.as_ref()?.created)
    }

    #[cfg(test)]
    pub fn with(status: &str, cancel_at: Option<i64>, item: Item) -> Self {
        Self {
            id: "sub_1".to_owned(),
            status: status.to_owned(),
            cancel_at,
            items: List { data: vec![item] },
            latest_invoice: None,
            money: Money::Kept,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
struct Invoice {
    created: i64,
    payments: Option<List<InvoicePayment>>,
}

#[derive(Debug, Clone, Deserialize)]
struct InvoicePayment {
    status: String,
    payment: PaidWith,
}

#[derive(Debug, Clone, Deserialize)]
struct PaidWith {
    /// `None` when it was marked as paid by hand.
    payment_intent: Option<String>,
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
    /// By the bank, after a dispute (`Stripe::completed_pages`).
    #[serde(skip)]
    pub taken_back: bool,
}

impl CompletedPage {
    fn disputed_payment(&self) -> Option<String> {
        let payment = self.payment_intent.as_ref()?;
        let is_disputed = payment.latest_charge.as_ref()?.disputed;
        is_disputed.then(|| payment.id.clone())
    }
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
    /// Stays true after the dispute ends, won or lost.
    pub disputed: bool,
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
