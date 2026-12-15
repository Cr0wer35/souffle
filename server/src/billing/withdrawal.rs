//! Changing one's mind within the 14 days of a purchase (`deadline`): the whole amount goes back, the subscription ends at
//! once. A purchase is a payment that buys something: a new subscription, a change of plan (by the month, then by the
//! year), or the lifetime offer. A plain renewal of the same plan is none (Mathis, 2026-12-15).
//!
//! A request made in time is written first, and kept until its money arrives: the next request, Stripe's events and the
//! night take it further, alone; we are told when it stalls.

use time::OffsetDateTime;

use super::BillingState;
use super::customer;
use super::deadline;
use super::departure::{self, Withdrawal};
use super::error::BillingError;
use super::offer::Offer;
use super::reason::{self, Departure, Reason};
use super::refund;
use super::stripe::{Bill, CompletedPage, Money, Payment, Subscription};
use super::sync;

/// Something bought whose days run, or ran lately, with money to give back.
#[derive(Debug, Clone)]
pub struct Purchase {
    /// The payment, at Stripe: `pi_…`.
    pub id: String,
    /// The subscription it paid for, ended with it; none for life.
    pub subscription: Option<String>,
    pub offer: Offer,
    pub cents: i64,
    /// The first instant that is too late.
    pub closes_at: OffsetDateTime,
}

impl Purchase {
    pub fn is_open_at(&self, at: OffsetDateTime) -> bool {
        self.closes_at > at
    }
}

/// Read at Stripe for the recent ones only, whatever became of them: stopped or not, its money can go back. Those of a
/// withdrawal already asked are not bought any more. Closed or not: each caller judges at its own time.
pub async fn still_open(
    state: &BillingState,
    stripe_id: &str,
    subscriptions: &[Subscription],
    pages: &[CompletedPage],
    now: OffsetDateTime,
) -> Result<Vec<Purchase>, BillingError> {
    let since = (now - deadline::LONGEST).unix_timestamp();
    let withdrawn = departure::withdrawn(&state.pool, stripe_id).await?;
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

/// `None` when nothing is left to give back, or when the bank already took it.
async fn purchase(
    state: &BillingState,
    subscription: Option<String>,
    offer: Offer,
    payment: &Payment,
) -> Result<Option<Purchase>, BillingError> {
    let Ok(bought_at) = OffsetDateTime::from_unix_timestamp(payment.paid_at) else {
        return Ok(None);
    };
    if payment.left == 0 || payment.money == Money::TakenBack {
        return Ok(None);
    }
    Ok(Some(Purchase {
        id: payment.id.clone(),
        subscription,
        offer,
        cents: payment.left,
        closes_at: deadline::closes_at(&state.pool, bought_at).await?,
    }))
}

/// Everything open at the time it was asked goes back, and what it paid for ends now. Written first: when Stripe does
/// not answer, or the money waits, the request stands and is shown under way (`shown`). `WithdrawClosed` when there is
/// nothing to give back and nothing asked today.
///
/// Once only: one request at a time for an account, each refund kept, and Stripe gives back no more than what was paid.
pub async fn withdraw(
    state: &BillingState,
    stripe_id: &str,
    reason: Option<Reason>,
    asked_at: OffsetDateTime,
) -> Result<(), BillingError> {
    let (open, unread) = match sync::customer(state, stripe_id).await {
        Ok(has) => (has.unwrap_or_default().purchases, None),
        // Stripe ne répond pas, mais la demande est faite : elle garde son heure, même si le délai finit ce soir.
        Err(failure) => (
            customer::open_at(&state.pool, stripe_id, asked_at).await?,
            Some(failure),
        ),
    };
    let open: Vec<&Purchase> = open.iter().filter(|purchase| purchase.is_open_at(asked_at)).collect();
    let code = reason::code(reason);
    let Some(withdrawal) = write_down(state, stripe_id, &open, code, asked_at).await? else {
        if let Some(failure) = unread {
            return Err(failure);
        }
        let latest = departure::latest(&state.pool, stripe_id).await?;
        return latest.map(|_| ()).ok_or(BillingError::WithdrawClosed);
    };
    if unread.is_none()
        && let Err(error) = finish(state, stripe_id, &withdrawal).await
    {
        tracing::warn!(%error, "a withdrawal is written and not finished: the night takes it further");
    }
    Ok(())
}

/// Before any money moves: what is open joins what was begun and not finished. `None` when there is neither.
async fn write_down(
    state: &BillingState,
    stripe_id: &str,
    open: &[&Purchase],
    reason: &str,
    asked_at: OffsetDateTime,
) -> Result<Option<Withdrawal>, sqlx::Error> {
    let begun = departure::unfinished(&state.pool, stripe_id).await?;
    let known = begun.as_ref().map_or(&[][..], |begun| &begun.purchases);
    let new: Vec<&Purchase> = open.iter().copied().filter(|p| !known.contains(&p.id)).collect();
    if new.is_empty() {
        return Ok(begun);
    }
    let begun = begun.as_ref().map(|begun| begun.id);
    departure::begin(&state.pool, stripe_id, begun, &new, reason, asked_at)
        .await
        .map(Some)
}

/// The money first: once a subscription is over, nothing would say any more that it has to go back. Done once the money
/// arrived; until then the request stands, and the night reads it again.
async fn finish(state: &BillingState, stripe_id: &str, withdrawal: &Withdrawal) -> Result<(), BillingError> {
    for (payment, offer) in withdrawal.purchases.iter().zip(&withdrawal.offers) {
        let offer = Offer::from_code(offer).unwrap_or(Offer::Month);
        refund::give_back(state, withdrawal, payment, offer).await?;
    }
    if !withdrawal.subscriptions.is_empty() {
        let running = state.stripe.subscriptions(stripe_id).await?;
        let ends = |s: &&Subscription| withdrawal.subscriptions.contains(&s.id) && !s.is_over();
        for subscription in running.iter().filter(ends) {
            state.stripe.cancel(&subscription.id).await?;
        }
        // Un arrêt demandé avant ne dit plus vrai : tout est fini maintenant.
        departure::undo_stops(&state.pool, stripe_id).await?;
    }
    sync::customer(state, stripe_id).await?;
    let given = refund::given(&state.pool, withdrawal.id).await?;
    if !given.has_left {
        return Ok(());
    }
    if let Some(code) = departure::finish(&state.pool, withdrawal.id).await? {
        reason::count(&state.pool, Departure::Withdraw, &code).await;
    }
    tracing::info!(cents = given.cents, "a purchase was given back within its 14 days");
    Ok(())
}

/// Every night for everybody (`None`), and for one customer after Stripe's word on a refund: what is under way goes to its
/// end. What the night cannot finish is told to us, each night, until it is settled: by then it failed twice at least.
pub async fn finish_all(state: &BillingState, only: Option<&str>) {
    let unfinished = match departure::all_unfinished(&state.pool).await {
        Ok(unfinished) => unfinished,
        Err(error) => return tracing::error!(%error, "withdrawals under way not read"),
    };
    let is_asked = |pending: &departure::Pending| only.is_none_or(|stripe_id| pending.stripe_id == stripe_id);
    for pending in unfinished.into_iter().filter(is_asked) {
        let turn = state.turns.of(pending.account_id.unwrap_or_default()).await;
        let finished = finish_one(state, &pending.stripe_id).await;
        drop(turn);
        if let Err(error) = finished {
            tracing::error!(customer = pending.stripe_id, departure = %pending.id, %error, "a withdrawal is still not finished");
            if only.is_none() {
                state.alerts.refund_owed(&pending.id.to_string());
            }
        }
    }
}

/// Read again once its turn came: the person may have asked again in the meantime.
async fn finish_one(state: &BillingState, stripe_id: &str) -> Result<(), BillingError> {
    match departure::unfinished(&state.pool, stripe_id).await? {
        Some(withdrawal) => finish(state, stripe_id, &withdrawal).await,
        None => Ok(()),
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
            closes_at,
        };
        assert!(purchase.is_open_at(closes_at - Duration::seconds(2)));
        assert!(!purchase.is_open_at(closes_at + Duration::seconds(1)));
    }
}
