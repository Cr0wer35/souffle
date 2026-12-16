//! Changing one's mind within the 14 days of a purchase (`deadline`): the whole amount goes back, what it bought ends
//! at once. A purchase is a payment that buys something: a new subscription, a change of plan (by the month, then by the
//! year), or the lifetime offer. A plain renewal of the same plan is none (Mathis, 2026-12-15).
//!
//! Each request stands alone: written with its own time and the payments it owes, it ends their access at once. Then
//! Stripe stops the subscriptions it ends, and each payment goes back on its own (`refund`); neither waits on the other,
//! and an error on one stops nothing else. The next request, Stripe's events and the night take it further; we are told
//! when it stalls, every day, well before the law's deadline.

use time::{Duration, OffsetDateTime};

use super::BillingState;
use super::customer;
use super::deadline;
use super::departure::{self, Withdrawal};
use super::error::BillingError;
use super::offer::Offer;
use super::owed::{self, Owing};
use super::reason::{self, Departure, Reason};
use super::refund::{self, Standing, WAITS_TOO_LONG};
use super::stripe::{Bill, CompletedPage, Payment, Subscription};
use super::sync;
use crate::alert::RefundTrouble;

/// A request not finished this long after it was asked is told to us, whatever holds it: the law gives 14 days.
const LATE: Duration = Duration::days(10);

/// Something bought whose days run, or ran lately, with money to give back.
#[derive(Debug, Clone)]
pub struct Purchase {
    /// The payment, at Stripe: `pi_…`.
    pub id: String,
    /// The subscription it paid for, ended with it; none for life.
    pub subscription: Option<String>,
    pub offer: Offer,
    /// What goes back to the card.
    pub cents: i64,
    /// What the bank already gave back of it, after a dispute it won: not ours to give a second time.
    pub lost_cents: i64,
    /// The first instant that is too late.
    pub closes_at: OffsetDateTime,
    /// The refunds Stripe lists of it, read right after it when it is about to be owed (`refunds_listed`): already out
    /// of `cents`. `None` as a plain reading leaves it, or when they could not be read.
    pub refunds_before: Option<Vec<String>>,
}

impl Purchase {
    pub fn is_open_at(&self, at: OffsetDateTime) -> bool {
        self.closes_at > at
    }

    pub fn owing(&self) -> Owing<'_> {
        Owing {
            payment: &self.id,
            offer: self.offer,
            cents: self.cents + self.lost_cents,
            taken_back_cents: self.lost_cents,
            refunds_before: self.refunds_before.as_deref(),
        }
    }
}

/// Read at Stripe for the recent ones only, whatever became of them: stopped or not, its money can go back. Those owed
/// back already are not bought any more. Closed or not: each caller judges at its own time.
pub async fn still_open(
    state: &BillingState,
    stripe_id: &str,
    subscriptions: &[Subscription],
    pages: &[CompletedPage],
    now: OffsetDateTime,
) -> Result<Vec<Purchase>, BillingError> {
    let since = (now - deadline::LONGEST).unix_timestamp();
    let withdrawn = owed::payments(&state.pool, stripe_id).await?;
    let mut purchases = Vec::new();
    let invoiced_lately = |s: &&Subscription| s.last_invoiced_at().is_some_and(|at| at > since);
    for subscription in subscriptions.iter().filter(invoiced_lately) {
        let bills = state.stripe.bills_of(&subscription.id).await?;
        for bill in bought(&bills).filter(|bill| bill.at > since && !withdrawn.contains(&bill.payment)) {
            if let Some(offer) = bill.offer.or_else(|| subscription.offer())
                && let Some(payment) = state.stripe.payment(&bill.payment).await?
            {
                let of = Some(subscription.id.clone());
                purchases.extend(purchase(state, of, offer, &payment).await?);
            }
        }
    }
    for page in pages.iter().filter(|page| page.created > since && page.is_lifetime()) {
        // Relu : la lecture qui précède a pu le rendre (une place de trop).
        if let Some(paid) = page.payment().filter(|paid| !withdrawn.contains(&paid.id))
            && let Some(payment) = state.stripe.payment(&paid.id).await?
        {
            purchases.extend(purchase(state, None, Offer::Lifetime, &payment).await?);
        }
    }
    Ok(purchases)
}

/// The bills that buy: all but a renewal, unless it renews into another plan than the bill before it.
fn bought(bills: &[Bill]) -> impl Iterator<Item = &Bill> {
    let before = std::iter::once(None).chain(bills.iter().map(Some));
    bills
        .iter()
        .zip(before)
        .filter(|(bill, before)| !bill.is_renewal || before.is_some_and(|before| before.offer != bill.offer))
        .map(|(bill, _)| bill)
}

/// `None` when nothing is left to give back: given back already, or by the bank after a dispute it won.
async fn purchase(
    state: &BillingState,
    subscription: Option<String>,
    offer: Offer,
    payment: &Payment,
) -> Result<Option<Purchase>, BillingError> {
    let Ok(bought_at) = OffsetDateTime::from_unix_timestamp(payment.paid_at) else {
        return Ok(None);
    };
    // Un litige ouvert ne ferme pas les 14 jours : la demande est écrite, et retenue tant que la banque a l'argent.
    if payment.left_to_give() <= 0 {
        return Ok(None);
    }
    Ok(Some(Purchase {
        id: payment.id.clone(),
        subscription,
        offer,
        cents: payment.left_to_give(),
        lost_cents: payment.disputes.lost_cents,
        closes_at: deadline::closes_at(&state.pool, bought_at).await?,
        refunds_before: None,
    }))
}

/// Everything open at the time it was asked, and not owed already, becomes a request of its own, written before any money
/// moves, its reason counted then. When Stripe does not answer, the request stands, shown under way (`shown`).
/// `WithdrawClosed` when nothing is open, nothing is under way and nothing was done today.
pub async fn withdraw(
    state: &BillingState,
    stripe_id: &str,
    reason: Option<Reason>,
    asked_at: OffsetDateTime,
) -> Result<(), BillingError> {
    let (open, unread) = match sync::customer(state, stripe_id).await {
        Ok(has) => (
            refunds_listed(state, has.unwrap_or_default().purchases, asked_at).await,
            None,
        ),
        // Stripe ne répond pas, mais la demande est faite : elle garde son heure, même si le délai finit ce soir.
        Err(failure) => (
            customer::open_at(&state.pool, stripe_id, asked_at).await?,
            Some(failure),
        ),
    };
    let is_read = unread.is_none();
    let open: Vec<&Purchase> = open.iter().filter(|purchase| purchase.is_open_at(asked_at)).collect();
    match departure::open_withdrawal(&state.pool, stripe_id, &open, asked_at).await? {
        Some(_) => reason::count(&state.pool, Departure::Withdraw, reason::code(reason)).await,
        None => nothing_new(state, stripe_id, unread).await?,
    }
    if is_read {
        take_further(state, stripe_id, When::Asked).await;
    }
    Ok(())
}

/// What Stripe already gave back of each purchase about to be owed, read right after the purchases themselves: it is out
/// of their `cents`, and never counted as given back for the request. One whose list cannot be read stays unknown: its
/// refunds made before the request are then the ones left out (`refund::adopt`).
async fn refunds_listed(state: &BillingState, mut open: Vec<Purchase>, asked_at: OffsetDateTime) -> Vec<Purchase> {
    for purchase in open.iter_mut().filter(|purchase| purchase.is_open_at(asked_at)) {
        match refund::listed(state, &purchase.id).await {
            Ok(before) => purchase.refunds_before = Some(before),
            Err(error) => tracing::warn!(%error, "the refunds of a purchase withdrawn were not read"),
        }
    }
    open
}

/// Asked again: the same answer while a request is under way or was done today; otherwise why nothing was written.
async fn nothing_new(state: &BillingState, stripe_id: &str, unread: Option<BillingError>) -> Result<(), BillingError> {
    let shown = departure::shown(&state.pool, stripe_id).await?;
    if shown.iter().any(|request| !request.is_done) {
        return Ok(());
    }
    if let Some(failure) = unread {
        return Err(failure);
    }
    match shown.is_empty() {
        true => Err(BillingError::WithdrawClosed),
        false => Ok(()),
    }
}

/// Who takes a request further: what is told to us depends on it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum When {
    /// The request itself, or Stripe's word on a refund.
    Asked,
    /// The night: the delays are judged, and Stripe that did not answer is told.
    Night,
}

/// Every request of the customer under way, the oldest first, each on its own. The caller holds its turn.
async fn take_further(state: &BillingState, stripe_id: &str, when: When) {
    let requests = match departure::unfinished(&state.pool, stripe_id).await {
        Ok(requests) => requests,
        Err(error) => return tracing::error!(customer = stripe_id, %error, "withdrawals under way not read"),
    };
    for request in &requests {
        let progress = finish(state, request).await;
        tell_us(state, request, &progress, when);
    }
}

/// What a turn of a request did.
struct Progress {
    /// Of the money.
    errors: Vec<BillingError>,
    /// Of Stripe's end of what it covers.
    end_errors: Vec<BillingError>,
    /// A refund waits.
    waits: bool,
    /// The bank holds a payment.
    disputed: bool,
    /// Every payment settled.
    is_done: bool,
    /// Every subscription it ends is over at Stripe.
    is_ended: bool,
}

async fn finish(state: &BillingState, request: &Withdrawal) -> Progress {
    let mut progress = Progress {
        errors: Vec::new(),
        end_errors: Vec::new(),
        waits: false,
        disputed: false,
        is_done: request.is_done,
        is_ended: request.is_ended,
    };
    if !request.is_ended {
        end(state, request, &mut progress).await;
    }
    // Même réglée, la fin a pu y ajouter ce que l'abonnement a prélevé depuis.
    give_back(state, request, &mut progress).await;
    progress
}

/// Its access ended when it was asked; here Stripe stops taking money for it. What the subscription billed that the
/// request owes is added first: once it is over, nothing would say so any more.
async fn end(state: &BillingState, request: &Withdrawal, progress: &mut Progress) {
    if !request.subscriptions.is_empty() {
        let listed = match state.stripe.subscriptions(&request.stripe_id).await {
            Ok(listed) => listed,
            Err(error) => return progress.end_errors.push(error.into()),
        };
        let before = progress.end_errors.len();
        for subscription in listed.iter().filter(|s| request.subscriptions.contains(&s.id)) {
            progress.end_errors.extend(end_one(state, request, subscription).await);
        }
        if progress.end_errors.len() > before {
            return;
        }
    }
    match end_here(state, request).await {
        Ok(()) => progress.is_ended = true,
        Err(error) => progress.end_errors.push(error.into()),
    }
}

async fn end_here(state: &BillingState, request: &Withdrawal) -> Result<(), sqlx::Error> {
    // Un arrêt de ces abonnements, demandé avant, ne dit plus vrai : ils sont finis. Celui d'un autre tient.
    departure::undo_stops_of(&state.pool, &request.stripe_id, &request.subscriptions).await?;
    departure::ended(&state.pool, request.id).await
}

/// Stopped first, whatever its bills say: they are still listed once it is over, and read again until they are.
async fn end_one(state: &BillingState, request: &Withdrawal, subscription: &Subscription) -> Vec<BillingError> {
    let cancelled = match subscription.is_over() {
        true => Ok(()),
        false => state.stripe.cancel(&subscription.id).await,
    };
    let billed = owe_what_it_billed(state, request, subscription).await;
    let errors = [cancelled.err().map(BillingError::from), billed.err()];
    errors.into_iter().flatten().collect()
}

/// What the subscription billed that its request owes and does not know of: a purchase open when it was asked that the
/// reading of then did not see (Stripe away), or anything paid since (a renewal before Stripe stopped it, a change of
/// plan).
async fn owe_what_it_billed(
    state: &BillingState,
    request: &Withdrawal,
    subscription: &Subscription,
) -> Result<(), BillingError> {
    let owed = owed::payments(&state.pool, &request.stripe_id).await?;
    let bills = state.stripe.bills_of(&subscription.id).await?;
    let bought: Vec<&str> = bought(&bills).map(|bill| bill.payment.as_str()).collect();
    let mut owing = Vec::new();
    for bill in bills.iter().filter(|bill| !owed.contains(&bill.payment)) {
        let is_since = bill.at >= request.asked_at.unix_timestamp();
        let Some(offer) = bill.offer.or_else(|| subscription.offer()) else {
            continue;
        };
        if !is_since && !bought.contains(&bill.payment.as_str()) {
            continue;
        }
        let Some(payment) = state.stripe.payment(&bill.payment).await? else {
            continue;
        };
        let of = Some(subscription.id.clone());
        let open = purchase(state, of, offer, &payment).await?;
        if let Some(mut open) = open.filter(|purchase| is_since || purchase.is_open_at(request.asked_at)) {
            // Lus juste après le paiement : ce qu'ils ont rendu n'est déjà plus dans ce qui reste dû.
            open.refunds_before = Some(refund::listed(state, &open.id).await?);
            owing.push(open);
        }
    }
    if !owing.is_empty() {
        let owing: Vec<Owing> = owing.iter().map(Purchase::owing).collect();
        departure::owe_more(&state.pool, request, &owing).await?;
    }
    Ok(())
}

/// Each payment on its own: one that fails holds none of the others.
async fn give_back(state: &BillingState, request: &Withdrawal, progress: &mut Progress) {
    let unsettled = match owed::unsettled(&state.pool, request.id).await {
        Ok(unsettled) => unsettled,
        Err(error) => return progress.errors.push(error.into()),
    };
    for payment in &unsettled {
        match refund::give_back(state, payment).await {
            Ok(Standing::Settled) => {}
            Ok(Standing::Waiting) => progress.waits = true,
            Ok(Standing::Disputed) => progress.disputed = true,
            Err(error) => progress.errors.push(error),
        }
    }
    match departure::finish_money(&state.pool, request.id).await {
        Ok(is_done) => progress.is_done = is_done,
        Err(error) => progress.errors.push(error.into()),
    }
    if progress.is_done && !request.is_done {
        tracing::info!("a purchase was given back within its 14 days");
    }
}

/// What holds a request, told to us once a day with its id, never an address.
fn tell_us(state: &BillingState, request: &Withdrawal, progress: &Progress, when: When) {
    for error in progress.errors.iter().chain(&progress.end_errors) {
        tracing::error!(customer = request.stripe_id, departure = %request.id, %error, "a withdrawal is not finished");
    }
    let troubles = progress.troubles(request.asked_at, OffsetDateTime::now_utc(), when);
    if !troubles.is_empty() {
        state.alerts.refund_owed(&request.id.to_string(), &troubles);
    }
}

impl Progress {
    fn troubles(&self, asked_at: OffsetDateTime, now: OffsetDateTime, when: When) -> Vec<RefundTrouble> {
        let mut troubles: Vec<RefundTrouble> = Vec::new();
        let errors = self.errors.iter();
        for trouble in errors.filter_map(|error| refund::trouble_of(error, when == When::Night)) {
            if !troubles.contains(&trouble) {
                troubles.push(trouble);
            }
        }
        if self.disputed {
            troubles.push(RefundTrouble::Disputed);
        }
        let is_final = |error: &BillingError| refund::trouble_of(error, false).is_some();
        if when == When::Night && !self.end_errors.is_empty() || self.end_errors.iter().any(is_final) {
            troubles.push(RefundTrouble::NotEnded);
        }
        let age = now - asked_at;
        if self.waits && age > WAITS_TOO_LONG && when == When::Night {
            troubles.push(RefundTrouble::Waits);
        }
        if !(self.is_done && self.is_ended) && age > LATE && when == When::Night {
            troubles.push(RefundTrouble::Late);
        }
        troubles
    }
}

/// Every night for everybody (`None`), and for one customer after Stripe's word on a refund: each request under way goes
/// further, in its account's turn.
pub async fn finish_all(state: &BillingState, only: Option<&str>) {
    let customers = match departure::all_unfinished(&state.pool).await {
        Ok(customers) => customers,
        Err(error) => return tracing::error!(%error, "withdrawals under way not read"),
    };
    let when = match only {
        Some(_) => When::Asked,
        None => When::Night,
    };
    let is_asked = |customer: &departure::Unfinished| only.is_none_or(|stripe_id| customer.stripe_id == stripe_id);
    for customer in customers.into_iter().filter(is_asked) {
        let _turn = state.turns.of(customer.account_id.unwrap_or_default()).await;
        take_further(state, &customer.stripe_id, when).await;
    }
}

#[cfg(test)]
mod tests {
    use time::Duration;
    use time::macros::datetime;

    use super::{Offer, Purchase};

    /// Demandé à 23 h 59 min 58 s le dernier soir, son tour venu passé minuit : jugé à l'heure de la demande, que `withdraw`
    /// passe, et non à celle de la lecture de Stripe.
    #[test]
    fn a_purchase_is_judged_at_the_time_it_was_asked() {
        let closes_at = datetime!(2026-12-29 23:00 UTC);
        let purchase = Purchase {
            id: "pi_1".to_owned(),
            subscription: None,
            offer: Offer::Month,
            cents: 899,
            lost_cents: 0,
            closes_at,
            refunds_before: None,
        };
        assert!(purchase.is_open_at(closes_at - Duration::seconds(2)));
        assert!(!purchase.is_open_at(closes_at + Duration::seconds(1)));
    }
}
