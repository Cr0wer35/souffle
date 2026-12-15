//! Changing one's mind within the 14 days of a purchase (`deadline`): the whole amount goes back, the subscription ends at
//! once. A purchase is a subscription with all that was paid for it, or a payment for life; a renewal is not one.

use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use super::BillingState;
use super::customer;
use super::deadline;
use super::departure::{self, Withdrawal};
use super::error::{BillingError, StripeFailure};
use super::offer::Offer;
use super::reason::{self, Departure, Reason};
use super::stripe::{CompletedPage, Money, Payment, Subscription};
use super::sync;
use crate::alert::Alert;

/// How long a request that moved no money keeps its place: asked on the last evening, it can still be done the next days.
const KEPT_WITHOUT_MONEY: Duration = Duration::days(3);

/// Something bought whose days still run, with money to give back.
#[derive(Debug, Clone)]
pub struct Purchase {
    /// At Stripe: `sub_…`, or `pi_…` for life.
    pub id: String,
    pub offer: Offer,
    pub cents: i64,
    /// The first instant that is too late.
    pub closes_at: OffsetDateTime,
}

/// Read at Stripe for the recent ones only, whatever became of them: stopped or not, its money can go back.
pub async fn still_open(
    state: &BillingState,
    subscriptions: &[Subscription],
    pages: &[CompletedPage],
    now: OffsetDateTime,
) -> Result<Vec<Purchase>, BillingError> {
    let recent = |made_at: i64| made_at > (now - deadline::LONGEST).unix_timestamp();
    let mut purchases = Vec::new();
    for subscription in subscriptions.iter().filter(|s| recent(s.created)) {
        if let Some(offer) = subscription.offer() {
            let payments = state.stripe.payments_of(&subscription.id).await?;
            purchases.extend(purchase(state, &subscription.id, offer, &payments, now).await?);
        }
    }
    for page in pages.iter().filter(|page| recent(page.created) && page.is_lifetime()) {
        // Relu : la lecture qui précède a pu le rendre (une place de trop).
        if let Some(paid) = page.payment()
            && let Some(payment) = state.stripe.payment(&paid.id).await?
        {
            purchases.extend(purchase(state, &paid.id, Offer::Lifetime, &[payment], now).await?);
        }
    }
    Ok(purchases)
}

/// `None` when it is too late, when nothing is left to give back, or when the bank already took a part of it.
async fn purchase(
    state: &BillingState,
    id: &str,
    offer: Offer,
    payments: &[Payment],
    now: OffsetDateTime,
) -> Result<Option<Purchase>, BillingError> {
    let first = payments.iter().map(|payment| payment.paid_at).min();
    let Some(bought_at) = first.and_then(|paid_at| OffsetDateTime::from_unix_timestamp(paid_at).ok()) else {
        return Ok(None);
    };
    let cents = payments.iter().map(|payment| payment.left).sum();
    if cents == 0 || payments.iter().any(|payment| payment.money == Money::TakenBack) {
        return Ok(None);
    }
    let closes_at = deadline::closes_at(&state.pool, bought_at).await?;
    Ok((closes_at > now).then(|| Purchase {
        id: id.to_owned(),
        offer,
        cents,
        closes_at,
    }))
}

/// Everything still open goes back, and what runs ends now. The cents given back; the same answer when asked again.
///
/// Once only: one request at a time for an account, each payment read again before it is given back, and Stripe itself
/// refuses to give back more than was paid.
pub async fn withdraw(
    state: &BillingState,
    stripe_id: &str,
    reason: Option<Reason>,
    asked_at: OffsetDateTime,
) -> Result<i64, BillingError> {
    let has = match sync::customer(state, stripe_id).await {
        Ok(has) => has.unwrap_or_default(),
        Err(failure) => {
            // Stripe ne répond pas, mais la demande est faite : elle garde son heure, même si le délai finit ce soir.
            let open = customer::open_at(&state.pool, stripe_id, asked_at).await?;
            write_down(state, stripe_id, &open, asked_at).await?;
            return Err(failure);
        }
    };
    let Some(withdrawal) = write_down(state, stripe_id, &has.purchases, asked_at).await? else {
        let nothing_left = has.kept.is_none() && !has.lifetime;
        let given_back = departure::just_given_back(&state.pool, stripe_id).await?;
        return given_back.filter(|_| nothing_left).ok_or(BillingError::WithdrawClosed);
    };
    finish(state, stripe_id, &withdrawal, reason).await?;
    Ok(withdrawal.cents)
}

/// Before any money moves: what is open joins what was begun and not finished. `None` when there is neither.
async fn write_down(
    state: &BillingState,
    stripe_id: &str,
    open: &[Purchase],
    asked_at: OffsetDateTime,
) -> Result<Option<Withdrawal>, sqlx::Error> {
    let begun = departure::unfinished(&state.pool, stripe_id).await?;
    let known = begun.as_ref().map_or(&[][..], |begun| &begun.purchases);
    let new: Vec<&Purchase> = open.iter().filter(|purchase| !known.contains(&purchase.id)).collect();
    if new.is_empty() {
        return Ok(begun);
    }
    let begun = begun.as_ref().map(|begun| begun.id);
    departure::begin(&state.pool, stripe_id, begun, &new, asked_at)
        .await
        .map(Some)
}

/// The money first: once a subscription is over, nothing would say any more that it has to go back.
async fn finish(
    state: &BillingState,
    stripe_id: &str,
    withdrawal: &Withdrawal,
    reason: Option<Reason>,
) -> Result<(), BillingError> {
    for purchase in &withdrawal.purchases {
        for payment in payments_of(state, purchase).await? {
            if payment.left > 0 && payment.money == Money::Kept {
                give_back(state, &payment.id).await?;
            }
        }
        if is_subscription(purchase) {
            state.stripe.cancel(purchase).await?;
        }
    }
    sync::customer(state, stripe_id).await?;
    // Un arrêt demandé avant ne dit plus vrai : tout est fini maintenant.
    departure::undo_stops(&state.pool, stripe_id).await?;
    departure::finish(&state.pool, withdrawal.id).await?;
    reason::count(&state.pool, Departure::Withdraw, reason).await;
    tracing::info!(cents = withdrawal.cents, "a purchase was given back within its 14 days");
    Ok(())
}

fn is_subscription(purchase: &str) -> bool {
    purchase.starts_with("sub_")
}

async fn payments_of(state: &BillingState, purchase: &str) -> Result<Vec<Payment>, StripeFailure> {
    match is_subscription(purchase) {
        true => state.stripe.payments_of(purchase).await,
        false => Ok(state.stripe.payment(purchase).await?.into_iter().collect()),
    }
}

/// A refusal may only mean that it went back in the meantime, by hand: read again before saying it did not.
async fn give_back(state: &BillingState, payment: &str) -> Result<(), BillingError> {
    let Err(failure) = state.stripe.refund(payment).await else {
        return Ok(());
    };
    let is_refused = match &failure {
        StripeFailure::Refused(status) => StripeFailure::is_final(*status),
        failure => matches!(failure, StripeFailure::RefundFailed),
    };
    if is_refused {
        if state
            .stripe
            .payment(payment)
            .await?
            .is_some_and(|payment| payment.left == 0)
        {
            return Ok(());
        }
        tracing::error!(
            payment,
            "a withdrawal was asked and Stripe refuses to give the money back"
        );
        state.alerts.raise(Alert::RefundRefused);
    }
    Err(failure.into())
}

/// Every night: what stopped half-way goes to its end. Where no money moved, the person was told that nothing was done and
/// may have changed their mind: left for them to ask again, then forgotten.
pub async fn finish_all(state: &BillingState) {
    let unfinished = match departure::all_unfinished(&state.pool).await {
        Ok(unfinished) => unfinished,
        Err(error) => return tracing::error!(%error, "withdrawals under way not read"),
    };
    for (stripe_id, account_id) in unfinished {
        if let Err(error) = finish_one(state, &stripe_id, account_id).await {
            tracing::error!(customer = stripe_id, %error, "a withdrawal is still not finished");
        }
    }
}

async fn finish_one(state: &BillingState, stripe_id: &str, account_id: Option<Uuid>) -> Result<(), BillingError> {
    let _turn = state.turns.of(account_id.unwrap_or_default()).await;
    // Relu une fois son tour venu : la personne a pu redemander entre-temps.
    let Some(withdrawal) = departure::unfinished(&state.pool, stripe_id).await? else {
        return Ok(());
    };
    let mut left = 0;
    for purchase in &withdrawal.purchases {
        left += payments_of(state, purchase).await?.iter().map(|p| p.left).sum::<i64>();
    }
    if left < withdrawal.cents {
        return finish(state, stripe_id, &withdrawal, None).await;
    }
    if withdrawal.asked_at < OffsetDateTime::now_utc() - KEPT_WITHOUT_MONEY {
        departure::forget(&state.pool, withdrawal.id).await?;
    }
    Ok(())
}
