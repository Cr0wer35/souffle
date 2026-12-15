//! Money given back, the only place that asks Stripe for it. For a withdrawal, payment by payment, each refund is kept
//! (`refunds`) and followed until the money arrives: a refund that left can come back weeks later, when the card was closed.
//! One that fails is asked once more under a new key; after that it is ours to settle, and we are told each time.

use sqlx::{PgExecutor, PgPool};
use time::Duration;
use uuid::Uuid;

use super::BillingState;
use super::departure::{self, Withdrawal};
use super::error::{BillingError, StripeFailure};
use super::offer::Offer;
use super::stripe::{Fate, Money, Refund};

/// Two refunds of a payment failed: the money goes back another way, by us.
const MOST_FAILED: usize = 2;
/// Stripe's clock and ours: a refund made this long before the request may still be one of its own.
const CLOCKS: Duration = Duration::minutes(1);

/// What a payment of a withdrawal needs. `Ok` once its money is on its way, or when nothing of it is ours to give back.
pub async fn give_back(
    state: &BillingState,
    withdrawal: &Withdrawal,
    payment: &str,
    offer: Offer,
) -> Result<(), BillingError> {
    let known = adopt(state, withdrawal, payment, offer).await?;
    if known.iter().any(|fate| *fate != Fate::Failed) {
        return Ok(());
    }
    if known.len() >= MOST_FAILED {
        return Err(StripeFailure::RefundFailed.into());
    }
    let Some(paid) = state.stripe.payment(payment).await? else {
        return Ok(());
    };
    if paid.money == Money::TakenBack {
        return Ok(departure::bank_took_some(&state.pool, withdrawal.id).await?);
    }
    if paid.left == 0 {
        return Ok(());
    }
    ask(state, withdrawal, payment, offer).await
}

/// What Stripe already gave back of the payment since the request, kept here: ours whose answer was lost, or one made by
/// hand in the dashboard. Their fates, the last one first.
async fn adopt(
    state: &BillingState,
    withdrawal: &Withdrawal,
    payment: &str,
    offer: Offer,
) -> Result<Vec<Fate>, BillingError> {
    let since = (withdrawal.asked_at - CLOCKS).unix_timestamp();
    let mut fates = Vec::new();
    for refund in state.stripe.refunds_of(payment).await? {
        if refund.created >= since {
            fates.push(keep(state, withdrawal.id, payment, offer, &refund).await?);
        }
    }
    Ok(fates)
}

async fn ask(state: &BillingState, withdrawal: &Withdrawal, payment: &str, offer: Offer) -> Result<(), BillingError> {
    let key = format!("refund-{payment}-{}", withdrawal.refund_try);
    match state.stripe.refund(payment, &key).await {
        Ok(refund) => match keep(state, withdrawal.id, payment, offer, &refund).await? {
            Fate::Failed => Err(StripeFailure::RefundFailed.into()),
            _ => Ok(()),
        },
        Err(failure) => {
            if let StripeFailure::Refused(status) = failure {
                // Stripe redonnerait cette erreur sous la même clé, pendant un jour au moins.
                departure::next_try(&state.pool, withdrawal.id).await?;
                if StripeFailure::is_final(status) {
                    tracing::error!(payment, %status, "a withdrawal was asked and Stripe refuses to give the money back");
                    state.alerts.refund_owed(payment);
                }
            }
            Err(failure.into())
        }
    }
}

/// Written as Stripe says it now. A refund seen failing for the first time owes the money again: its withdrawal is under
/// way again, the next try takes a new key (the old one would answer this refund), and we hear of it.
async fn keep(
    state: &BillingState,
    departure: Uuid,
    payment: &str,
    offer: Offer,
    refund: &Refund,
) -> Result<Fate, sqlx::Error> {
    let fate = refund.fate();
    let mut tx = state.pool.begin().await?;
    let was = sqlx::query_scalar!("SELECT status FROM refunds WHERE refund = $1 FOR UPDATE", refund.id)
        .fetch_optional(&mut *tx)
        .await?;
    sqlx::query!(
        "INSERT INTO refunds (refund, departure_id, payment, offer, cents, status) VALUES ($1, $2, $3, $4, $5, $6)
         ON CONFLICT (refund) DO UPDATE SET status = EXCLUDED.status, cents = EXCLUDED.cents",
        refund.id,
        departure,
        payment,
        offer.as_str(),
        refund.amount,
        fate.as_str()
    )
    .execute(&mut *tx)
    .await?;
    let fails_now = fate == Fate::Failed && was.as_deref() != Some(Fate::Failed.as_str());
    if fails_now {
        departure::owed_again(&mut *tx, departure).await?;
    }
    tx.commit().await?;
    if fails_now {
        tracing::error!(
            payment,
            refund = refund.id,
            "a refund of a withdrawal failed: the money is owed again"
        );
        state.alerts.refund_owed(&format!("{payment} ({})", refund.id));
    }
    Ok(fate)
}

/// Read again: those that wait, and those that left lately, since Stripe may bring them back for 30 days. Then each
/// withdrawal they belong to is taken further. For one customer, after an event of Stripe; for everybody, at night.
pub async fn follow(state: &BillingState, stripe_id: Option<&str>) {
    let followed = match to_follow(&state.pool, stripe_id).await {
        Ok(followed) => followed,
        Err(error) => return tracing::error!(%error, "refunds to follow not read"),
    };
    for (refund, departure, payment, offer) in followed {
        if let Err(error) = follow_one(state, &refund, departure, &payment, &offer).await {
            tracing::error!(departure = %departure, %error, "a refund was not read again");
        }
    }
}

async fn follow_one(
    state: &BillingState,
    refund: &str,
    departure: Uuid,
    payment: &str,
    offer: &str,
) -> Result<(), BillingError> {
    let now = state.stripe.refund_now(refund).await?;
    let offer = Offer::from_code(offer).unwrap_or(Offer::Month);
    keep(state, departure, payment, offer, &now).await?;
    Ok(())
}

async fn to_follow(pool: &PgPool, stripe_id: Option<&str>) -> Result<Vec<(String, Uuid, String, String)>, sqlx::Error> {
    let rows = sqlx::query!(
        "SELECT r.refund, r.departure_id, r.payment, r.offer FROM refunds r JOIN departures d ON d.id = r.departure_id
         WHERE r.status <> 'failed' AND r.created_at > now() - interval '60 days'
           AND ($1::text IS NULL OR d.stripe_id = $1)",
        stripe_id
    )
    .fetch_all(pool)
    .await?;
    let rows = rows.into_iter();
    Ok(rows
        .map(|row| (row.refund, row.departure_id, row.payment, row.offer))
        .collect())
}

/// What a withdrawal gave back, its money on its way or arrived: the cents and what they had bought.
pub struct Given {
    pub cents: i64,
    pub offers: Vec<Offer>,
    /// Every refund left: none waits.
    pub has_left: bool,
}

pub async fn given(executor: impl PgExecutor<'_>, departure: Uuid) -> Result<Given, sqlx::Error> {
    let rows = sqlx::query!(
        "SELECT offer, cents, status FROM refunds WHERE departure_id = $1 AND status <> 'failed' ORDER BY created_at",
        departure
    )
    .fetch_all(executor)
    .await?;
    let mut offers: Vec<Offer> = rows.iter().filter_map(|row| Offer::from_code(&row.offer)).collect();
    offers.dedup();
    Ok(Given {
        cents: rows.iter().map(|row| row.cents).sum(),
        offers,
        has_left: rows.iter().all(|row| Fate::from_code(&row.status) == Fate::Succeeded),
    })
}

/// Paid for nothing (`sync`): a lifetime payment past the last place, a second subscription. A refusal for good must not
/// hold the rest: it is left to us, in the dashboard. Asked again with the next reading, under the same key.
pub async fn paid_for_nothing(state: &BillingState, payment: &str) -> Result<(), BillingError> {
    match state.stripe.refund(payment, &format!("refund-{payment}")).await {
        Ok(refund) if refund.fate() == Fate::Failed => {
            tracing::error!(payment, "a refund did not go through: look at it in the dashboard");
        }
        Ok(_) => tracing::warn!(payment, "a payment was given back: it was for nothing"),
        Err(StripeFailure::Refused(status)) if StripeFailure::is_final(status) => {
            tracing::error!(payment, %status, "Stripe refuses to give a payment back: look at it in the dashboard");
        }
        Err(failure) => return Err(failure.into()),
    }
    Ok(())
}

/// The time the law gives to pay a withdrawal back, from the request (code de la consommation, L. 221-24).
pub const OWED_WITHIN: Duration = Duration::days(14);
