//! The calls to Stripe, and the part of its answers we read.

use std::collections::HashMap;
use std::time::Duration;

use reqwest::StatusCode;
use serde::Deserialize;
use serde::de::{DeserializeOwned, IgnoredAny};

use super::error::StripeFailure;
use super::offer::{HalfPrice, Offer};

/// On a subscription, in its metadata: the offer to stay was taken there.
const STAY: &str = "souffle_stay";
/// On a refund, in its metadata: asked by us, for the payment owed that it names. Our own are known by it, whatever
/// the second they were made in.
const OWED: &str = "souffle_owed";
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
                subscription.money = self
                    .payment(payment)
                    .await?
                    .map_or(Money::Kept, |read| read.payment.money);
            }
        }
        Ok(subscriptions)
    }

    /// What was paid for a subscription, renewals included, the oldest first. Asked for those invoiced lately only
    /// (`withdrawal`); the payments themselves are read for the recent ones.
    pub async fn bills_of(&self, subscription: &str) -> Result<Vec<Bill>, StripeFailure> {
        let query = [
            ("subscription", subscription),
            ("status", "paid"),
            ("limit", MOST),
            ("expand[0]", "data.payments"),
        ];
        let invoices: List<Invoice> = self.get("/v1/invoices", &query).await?;
        let mut bills: Vec<Bill> = invoices.data.iter().filter_map(Invoice::bill).collect();
        bills.sort_by_key(|bill| bill.at);
        Ok(bills)
    }

    /// What a subscription billed and nobody paid, which Stripe could still ask for: open or uncollectible.
    pub async fn unpaid_invoices(&self, subscription: &str) -> Result<Vec<String>, StripeFailure> {
        let query = [("subscription", subscription), ("limit", MOST)];
        let invoices: List<Invoice> = self.get("/v1/invoices", &query).await?;
        let unpaid = invoices
            .data
            .into_iter()
            .filter(|invoice| matches!(invoice.status.as_deref(), Some("open" | "uncollectible")));
        Ok(unpaid.map(|invoice| invoice.id).collect())
    }

    /// Nobody owes it any more, for good: a voided invoice is not payable, and stays to be read.
    pub async fn void(&self, invoice: &str) -> Result<(), StripeFailure> {
        self.post::<Object>(&format!("/v1/invoices/{invoice}/void"), &[])
            .await
            .map(|_| ())
    }

    /// A payment with its refunds, in one answer: what is left of it and what was given back of it are of the same
    /// instant. `None` for one that took no money.
    pub async fn payment(&self, payment: &str) -> Result<Option<PaymentRead>, StripeFailure> {
        let path = format!("/v1/payment_intents/{payment}");
        // Stripe ne dit les remboursements d'un paiement que si on les demande (« includable »).
        let expand = [("expand[0]", "latest_charge"), ("expand[1]", "latest_charge.refunds")];
        let read: PaymentIntent = self.get(&path, &expand).await?;
        let Some(charge) = &read.latest_charge else {
            return Ok(None);
        };
        let refunds = match &charge.refunds {
            Some(said) if !said.has_more => said.data.clone(),
            // Plus qu'il n'en dit d'un coup : leur liste, lue juste après. Un de plus qu'à l'instant du reste n'est alors
            // retiré d'aucun dû qu'il n'a pas déjà diminué : au pire Stripe a moins que ce qui est dû, et le dit.
            Some(_) => self.refunds_of(payment).await?,
            None => return Err(StripeFailure::Unreadable),
        };
        let disputes = match charge.disputed {
            true => self.disputes_of(&read.id).await?,
            false => Disputes::default(),
        };
        Ok(read.payment(disputes).map(|payment| PaymentRead { payment, refunds }))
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
                page.disputes = self.disputes_of(&payment).await?;
            }
        }
        Ok(list.data)
    }

    /// What the bank's disputes of the payment did, all of them together.
    async fn disputes_of(&self, payment: &str) -> Result<Disputes, StripeFailure> {
        let query = [("payment_intent", payment), ("limit", MOST)];
        let list: List<Dispute> = self.get("/v1/disputes", &query).await?;
        let states = list.data.iter().map(|dispute| Disputed::of(&dispute.status));
        let lost = list
            .data
            .iter()
            .filter(|dispute| Disputed::of(&dispute.status) == Disputed::Lost);
        Ok(Disputes {
            worst: states.max().unwrap_or_default(),
            lost_cents: lost.map(|dispute| dispute.amount).sum(),
        })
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

    /// That much of the payment, said: without an amount Stripe gives back all that is left of it, which may be more
    /// than what is owed once a part went back another way. Asked again under the same key, Stripe answers what it
    /// answered the first time, for a day at least, an error included; with another request under that key, it refuses.
    /// It carries our name: one whose answer was lost is known as ours when it is read again.
    pub async fn refund(&self, payment: &str, cents: i64, key: &str) -> Result<Refund, StripeFailure> {
        let request = self.client.post(format!("{}/v1/refunds", self.base_url));
        let request = request.header("Idempotency-Key", key);
        let form = [
            ("payment_intent", payment),
            ("amount", &cents.to_string()),
            (&format!("metadata[{OWED}]"), payment),
        ];
        self.answer(request.form(&form)).await
    }

    /// Every refund of a payment, ours or made by hand, the last one first: for one that has more than Stripe says
    /// with the payment itself (`payment`).
    async fn refunds_of(&self, payment: &str) -> Result<Vec<Refund>, StripeFailure> {
        let query = [("payment_intent", payment), ("limit", MOST)];
        let list: List<Refund> = self.get("/v1/refunds", &query).await?;
        Ok(list.data)
    }

    /// What became of it: a refund that left can come back weeks later.
    pub async fn refund_now(&self, refund: &str) -> Result<Refund, StripeFailure> {
        self.get(&format!("/v1/refunds/{refund}"), &[]).await
    }

    /// It runs until the end of what is paid, then stops by itself.
    pub async fn stop_at_period_end(&self, subscription: &Subscription) -> Result<(), StripeFailure> {
        self.free_of_schedule(subscription).await?;
        self.change(&subscription.id, &[("cancel_at_period_end", "true")]).await
    }

    /// It renews again. The portal writes a date where we ask for the end of the period: each is undone in its own way.
    pub async fn go_on(&self, subscription: &Subscription) -> Result<(), StripeFailure> {
        self.free_of_schedule(subscription).await?;
        let undone = match subscription.cancel_at_period_end {
            true => [("cancel_at_period_end", "false"), ("proration_behavior", "none")],
            false => [("cancel_at", ""), ("proration_behavior", "none")],
        };
        self.change(&subscription.id, &undone).await
    }

    /// The discount and its trace in one call: one is never there without the other.
    pub async fn halve(&self, subscription: &Subscription) -> Result<(), StripeFailure> {
        self.half_price_coupon().await?;
        self.free_of_schedule(subscription).await?;
        let form = [
            ("discounts[0][coupon]", HalfPrice::COUPON),
            (&format!("metadata[{STAY}]"), "taken"),
            ("proration_behavior", "none"),
        ];
        self.change(&subscription.id, &form).await
    }

    /// Ours, made the first time it is needed. One of that name with other numbers was made by hand: the price we announce
    /// would be false, so nothing is done.
    async fn half_price_coupon(&self) -> Result<(), StripeFailure> {
        let coupon = match self.get(&format!("/v1/coupons/{}", HalfPrice::COUPON), &[]).await {
            Err(StripeFailure::Refused(StatusCode::NOT_FOUND)) => {
                let form = [
                    ("id", HalfPrice::COUPON),
                    ("name", "Deux mois à moitié prix"),
                    ("amount_off", &HalfPrice::CENTS_OFF.to_string()),
                    ("currency", "eur"),
                    ("duration", "repeating"),
                    ("duration_in_months", &HalfPrice::MONTHS.to_string()),
                ];
                self.post::<Coupon>("/v1/coupons", &form).await?
            }
            answer => answer?,
        };
        let is_ours = coupon.valid
            && coupon.amount_off == Some(HalfPrice::CENTS_OFF)
            && coupon.currency.as_deref() == Some("eur")
            && coupon.duration_in_months == Some(HalfPrice::MONTHS);
        is_ours.then_some(()).ok_or(StripeFailure::WrongCoupon)
    }

    /// The portal holds a change of price planned for later in a schedule, and Stripe refuses any other change until it is
    /// let go. Who leaves, comes back or takes the offer keeps the price they have now.
    async fn free_of_schedule(&self, subscription: &Subscription) -> Result<(), StripeFailure> {
        let Some(schedule) = &subscription.schedule else {
            return Ok(());
        };
        let path = format!("/v1/subscription_schedules/{schedule}/release");
        self.post::<Object>(&path, &[]).await.map(|_| ())
    }

    async fn change(&self, subscription: &str, form: &[(&str, &str)]) -> Result<(), StripeFailure> {
        self.post::<Object>(&format!("/v1/subscriptions/{subscription}"), form)
            .await
            .map(|_| ())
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

#[derive(Debug, Clone, Deserialize)]
pub struct Refund {
    pub id: String,
    pub amount: i64,
    status: Option<String>,
    /// Stripe says `null` or nothing for one that has none.
    #[serde(default)]
    metadata: Option<HashMap<String, String>>,
}

impl Refund {
    /// Asked by us for that payment owed: it says so itself (`Stripe::refund`).
    pub fn is_ours_for(&self, payment: &str) -> bool {
        let named = self.metadata.as_ref().and_then(|metadata| metadata.get(OWED));
        named.is_some_and(|named| named == payment)
    }

    pub fn fate(&self) -> Fate {
        match self.status.as_deref() {
            Some("succeeded") => Fate::Succeeded,
            Some("failed" | "canceled") => Fate::Failed,
            // `pending` quand notre solde ne suffit pas, `requires_action` pour d'autres moyens de paiement.
            _ => Fate::Pending,
        }
    }
}

/// Where the money of a refund is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Fate {
    /// Not left yet: the balance is short, or the bank is asked.
    Pending,
    /// Left. It can still fail later: the card was closed.
    Succeeded,
    /// Back on our balance: it is still owed.
    Failed,
}

impl Fate {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Pending => "pending",
            Self::Succeeded => "succeeded",
            Self::Failed => "failed",
        }
    }

    /// From our own table.
    pub fn from_code(code: &str) -> Self {
        [Self::Succeeded, Self::Failed]
            .into_iter()
            .find(|fate| fate.as_str() == code)
            .unwrap_or(Self::Pending)
    }
}

#[derive(Deserialize)]
struct Coupon {
    valid: bool,
    amount_off: Option<i64>,
    currency: Option<String>,
    duration_in_months: Option<u32>,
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
    /// What is disputed, in cents: the whole payment, or a part of it.
    amount: i64,
}

/// What the disputes of a payment did, all of them together.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Disputes {
    /// The one that holds the payment most.
    pub worst: Disputed,
    /// What the bank gave back to the customer, over those it won.
    pub lost_cents: i64,
}

/// What a bank's dispute does to a payment (`status` of a dispute at Stripe), the one that holds it most last.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Default)]
pub enum Disputed {
    /// None, won, prevented, or a question of the bank that closed without moving money.
    #[default]
    No,
    /// A question of the bank that moved no money yet: it may become a dispute. A full refund may answer it (Stripe).
    Asked,
    /// The bank gave its amount back to the customer: for good, and nothing more of it is held.
    Lost,
    /// The bank holds the money until it decides. Stripe advises accepting it rather than refunding.
    Open,
}

impl Disputed {
    fn of(status: &str) -> Self {
        match status {
            "won" | "prevented" | "warning_closed" => Self::No,
            _ if status.starts_with("warning_") => Self::Asked,
            "lost" => Self::Lost,
            // needs_response, under_review, appeal_…, and what Stripe may add.
            _ => Self::Open,
        }
    }

    /// What it bought is no longer the customer's: the bank has the money, for now or for good.
    fn takes_back(self) -> bool {
        matches!(self, Self::Open | Self::Lost)
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct Subscription {
    pub id: String,
    /// Text: Stripe may add some, which then give nothing.
    pub status: String,
    /// Set when it stops by itself, now or at the end of what is paid.
    pub cancel_at: Option<i64>,
    /// How it was asked: true through us, false for a date set by the portal.
    #[serde(default)]
    cancel_at_period_end: bool,
    /// When its end was last asked, while it runs to it.
    canceled_at: Option<i64>,
    cancellation_details: Option<CancellationDetails>,
    pub created: i64,
    schedule: Option<String>,
    discounts: Option<Vec<IgnoredAny>>,
    #[serde(default)]
    metadata: HashMap<String, String>,
    items: List<Item>,
    latest_invoice: Option<Invoice>,
    /// Known after `Stripe::subscriptions_and_money`.
    #[serde(skip)]
    pub money: Money,
}

#[derive(Debug, Clone, Deserialize)]
struct CancellationDetails {
    /// `cancellation_requested` (the API, the dashboard), `payment_disputed`, `payment_failed`; text, Stripe may add some.
    reason: Option<String>,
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

    /// Its end was asked by somebody (the API, the dashboard, the portal): not one Stripe ended by itself after a dispute
    /// or a refused card, as its billing settings say, nor one of the test mode that Stripe lets expire.
    pub fn is_stopped_by_request(&self) -> bool {
        let reason = self
            .cancellation_details
            .as_ref()
            .and_then(|details| details.reason.as_deref());
        let by_stripe = matches!(
            reason,
            Some("payment_disputed" | "payment_failed" | "canceled_by_retention_policy")
        );
        self.cancel_at.is_some() && !by_stripe
    }

    /// When its end was last asked, if Stripe says.
    pub fn stop_asked_at(&self) -> Option<i64> {
        self.canceled_at
    }

    /// Its period is paid: it can run to its end.
    pub fn is_paid(&self) -> bool {
        matches!(self.status.as_str(), "active" | "trialing")
    }

    /// Ours has one item.
    pub fn item(&self) -> Option<&Item> {
        self.items.data.first()
    }

    /// The payment of its last invoice, if it went through.
    pub fn last_payment(&self) -> Option<&str> {
        self.latest_invoice.as_ref()?.payment()
    }

    /// `None` for a rhythm that is not ours.
    pub fn offer(&self) -> Option<Offer> {
        match self.item()?.price.recurring.as_ref()?.interval.as_str() {
            "month" => Some(Offer::Month),
            "year" => Some(Offer::Year),
            _ => None,
        }
    }

    pub fn is_discounted(&self) -> bool {
        self.discounts.as_ref().is_some_and(|discounts| !discounts.is_empty())
    }

    /// Now or before, the discount over or not.
    pub fn took_half_price(&self) -> bool {
        self.metadata.contains_key(STAY)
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
            cancel_at_period_end: false,
            canceled_at: None,
            cancellation_details: None,
            created: item.current_period_start,
            schedule: None,
            discounts: None,
            metadata: HashMap::new(),
            items: List { data: vec![item] },
            latest_invoice: None,
            money: Money::Kept,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
struct Invoice {
    id: String,
    /// draft, open, paid, uncollectible or void.
    status: Option<String>,
    created: i64,
    payments: Option<List<InvoicePayment>>,
    /// `subscription_cycle` for a renewal; `subscription_create` and `subscription_update` for a purchase.
    billing_reason: Option<String>,
    lines: Option<List<Line>>,
}

impl Invoice {
    fn payment(&self) -> Option<&str> {
        let payments = self.payments.as_ref()?;
        let paid = payments.data.iter().find(|payment| payment.status == "paid")?;
        paid.payment.payment_intent.as_deref()
    }

    fn bill(&self) -> Option<Bill> {
        Some(Bill {
            at: self.created,
            payment: self.payment()?.to_owned(),
            offer: self.offer(),
            is_renewal: self.billing_reason.as_deref() == Some("subscription_cycle"),
        })
    }

    /// The rhythm of the period it pays: its longest line, as a change of plan also carries what is left of the old one.
    fn offer(&self) -> Option<Offer> {
        let lines = &self.lines.as_ref()?.data;
        let longest = lines.iter().map(|line| line.period.end - line.period.start).max()?;
        let days = longest / 86_400;
        Some(if days > 60 { Offer::Year } else { Offer::Month })
    }
}

/// A paid invoice of a subscription.
#[derive(Debug, Clone)]
pub struct Bill {
    /// When it was made: at the purchase, the change or the renewal.
    pub at: i64,
    pub payment: String,
    /// What its period is: `None` when Stripe gave no line.
    pub offer: Option<Offer>,
    /// A new period of the same subscription, by itself.
    pub is_renewal: bool,
}

#[derive(Debug, Clone, Deserialize)]
struct Line {
    period: Period,
}

#[derive(Debug, Clone, Deserialize)]
struct Period {
    start: i64,
    end: i64,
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
    /// What the bank did, after a dispute (`Stripe::completed_pages`).
    #[serde(skip)]
    pub disputes: Disputes,
}

impl CompletedPage {
    fn disputed_payment(&self) -> Option<String> {
        let payment = self.payment_intent.as_ref()?;
        let is_disputed = payment.latest_charge.as_ref()?.disputed;
        is_disputed.then(|| payment.id.clone())
    }

    pub fn is_lifetime(&self) -> bool {
        let offer = self.metadata.get("offer");
        offer.is_some_and(|offer| offer == Offer::Lifetime.as_str()) && self.payment_status == "paid"
    }

    /// `None` for a subscription, or one that took no money.
    pub fn payment(&self) -> Option<Payment> {
        self.payment_intent.as_ref()?.payment(self.disputes)
    }
}

/// A payment read by itself (`Stripe::payment`), and every refund Stripe has of it, ours or made by hand, the last one
/// first: said in the same answer as what is left of it.
#[derive(Debug, Clone)]
pub struct PaymentRead {
    pub payment: Payment,
    pub refunds: Vec<Refund>,
}

impl PaymentRead {
    /// The refunds (`re_…`) already out of what is left of it.
    pub fn refund_ids(&self) -> Vec<String> {
        self.refunds.iter().map(|refund| refund.id.clone()).collect()
    }
}

/// Money taken from a card, and where it is now.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Payment {
    pub id: String,
    pub paid_at: i64,
    /// What is still ours, in cents, as the charge says: a part may have been given back by hand.
    pub left: i64,
    pub money: Money,
    pub disputes: Disputes,
}

impl Payment {
    /// What Stripe can still give back of it: not what the bank already did.
    pub fn left_to_give(&self) -> i64 {
        self.left - self.disputes.lost_cents
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct PaymentIntent {
    pub id: String,
    pub latest_charge: Option<Charge>,
}

impl PaymentIntent {
    fn payment(&self, disputes: Disputes) -> Option<Payment> {
        let charge = self.latest_charge.as_ref()?;
        Some(Payment {
            id: self.id.clone(),
            paid_at: charge.created,
            left: charge.amount_captured - charge.amount_refunded,
            money: match (charge.refunded, disputes.worst.takes_back()) {
                (true, _) => Money::GivenBack,
                (_, true) => Money::TakenBack,
                _ => Money::Kept,
            },
            disputes,
        })
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct Charge {
    created: i64,
    amount_captured: i64,
    amount_refunded: i64,
    /// All of it.
    pub refunded: bool,
    /// Stays true after the dispute ends, won or lost.
    pub disputed: bool,
    /// Its refunds, said only when asked for (`Stripe::payment`).
    refunds: Option<Said<Refund>>,
}

/// A list Stripe says inside another object: its first ones, and whether there are more.
#[derive(Debug, Clone, Deserialize)]
struct Said<T> {
    data: Vec<T>,
    has_more: bool,
}

#[cfg(test)]
mod tests {
    use super::{Disputed, SecretKey};

    /// Les statuts que Stripe documente (API des litiges, 2026-12-16), et ce qu'il pourrait ajouter.
    #[test]
    fn only_a_lost_dispute_gave_the_money_back() {
        for (status, expected) in [
            ("warning_needs_response", Disputed::Asked),
            ("warning_under_review", Disputed::Asked),
            ("warning_closed", Disputed::No),
            ("needs_response", Disputed::Open),
            ("under_review", Disputed::Open),
            ("appeal_needs_response", Disputed::Open),
            ("appeal_under_review", Disputed::Open),
            ("won", Disputed::No),
            ("prevented", Disputed::No),
            ("lost", Disputed::Lost),
            ("from_the_future", Disputed::Open),
        ] {
            assert_eq!(Disputed::of(status), expected, "{status}");
        }
    }

    #[test]
    fn a_key_that_takes_real_money_is_refused() {
        let accepted = |key: &str| SecretKey::for_tests(key.to_owned()).is_some();
        assert!(accepted("sk_test_1") && accepted("rk_test_1"));
        for key in ["sk_live_1", "rk_live_1", "pk_test_1", "whsec_1", ""] {
            assert!(!accepted(key), "{key}");
        }
    }
}
