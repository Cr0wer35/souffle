//! Money given back, the only place that asks Stripe for it: payment by payment (`owed`), each refund kept (`refunds`)
//! and followed until the money arrives. A refund that left can come back weeks later, when the card was closed; one that
//! waits on our balance can wait 45 days, then fail. A payment whose refunds failed twice is ours to settle by hand.

use sqlx::PgPool;
use time::Duration;

use super::BillingState;
use super::departure;
use super::error::{BillingError, StripeFailure};
use super::offer::Offer;
use super::owed::{self, Owed, Owing};
use super::stripe::{Disputed, Fate, Refund};
use crate::alert::RefundTrouble;

/// Two refunds of a payment failed: the money goes back another way, by us.
const MOST_FAILED: i64 = 2;
/// Stripe's clock and ours: a refund made this long before the request may still be one of its own.
const CLOCKS: Duration = Duration::minutes(1);

/// The time the law gives to pay a withdrawal back, from the request (code de la consommation, L. 221-24).
pub const OWED_WITHIN: Duration = Duration::days(14);
/// A refund waiting this long is told to us: Stripe keeps one waiting for our balance up to 45 days, then it fails.
pub const WAITS_TOO_LONG: Duration = Duration::days(3);

/// Where a payment owed stands after its turn. What is not one of these is an error: Stripe did not answer, refused,
/// or the refund is stuck.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Standing {
    /// Given back in full, by Stripe or by hand, or taken back by the bank.
    Settled,
    /// A refund waits: our balance is short, or the bank is asked.
    Waiting,
    /// The bank holds the money: nothing is given back while its dispute is open.
    Disputed,
}

/// One turn for one payment: what Stripe already did is kept first, then a refund is asked if nothing is on its way.
pub async fn give_back(state: &BillingState, owed: &Owed) -> Result<Standing, BillingError> {
    adopt(state, owed).await?;
    if let Some(standing) = known(&state.pool, owed).await? {
        return Ok(standing);
    }
    let Some(paid) = state.stripe.payment(&owed.payment).await? else {
        return Err(StripeFailure::RefundStuck.into());
    };
    match paid.dispute {
        Disputed::Lost => {
            owed::taken_back(&state.pool, &owed.payment).await?;
            return Ok(Standing::Settled);
        }
        Disputed::Open => return Ok(Standing::Disputed),
        // Une simple question de la banque : un remboursement entier y répond (Stripe, « How disputes work »).
        Disputed::Asked | Disputed::No => {}
    }
    let failed = owed::standing(&state.pool, &owed.payment).await?.failed;
    // Rien de reste sur le paiement alors qu'une part est due : seule notre table dit ce qui est parti.
    if failed >= MOST_FAILED || paid.left == 0 {
        return Err(StripeFailure::RefundStuck.into());
    }
    ask(state, owed).await
}

/// Settled or waiting, from what is kept here; `None` when nothing is on its way.
async fn known(pool: &PgPool, owed: &Owed) -> Result<Option<Standing>, sqlx::Error> {
    let standing = owed::standing(pool, &owed.payment).await?;
    Ok(match (standing.is_settled, standing.waits) {
        (true, _) => Some(Standing::Settled),
        (false, true) => Some(Standing::Waiting),
        (false, false) => None,
    })
}

/// What Stripe already gave back of the payment since it is owed, kept here: ours whose answer was lost, or one made by
/// hand in the dashboard.
async fn adopt(state: &BillingState, owed: &Owed) -> Result<(), BillingError> {
    let since = (owed.since - CLOCKS).unix_timestamp();
    for refund in state.stripe.refunds_of(&owed.payment).await? {
        if refund.created >= since {
            keep(state, owed, &refund).await?;
        }
    }
    Ok(())
}

/// Without an amount: Stripe gives back what is left of the payment, never more. A new key only after an error or a
/// failure, the try kept with the payment.
async fn ask(state: &BillingState, owed: &Owed) -> Result<Standing, BillingError> {
    let key = format!(
        "refund-{}-{}",
        owed.payment,
        owed::refund_try(&state.pool, &owed.payment).await?
    );
    match state.stripe.refund(&owed.payment, &key).await {
        Ok(refund) => match keep(state, owed, &refund).await? {
            Fate::Failed => Err(StripeFailure::RefundFailed.into()),
            Fate::Pending => Ok(Standing::Waiting),
            // Stripe avait moins à rendre que ce qui est dû : c'est à nous.
            Fate::Succeeded => known(&state.pool, owed).await?.ok_or(StripeFailure::RefundStuck.into()),
        },
        Err(failure) => {
            if let StripeFailure::Refused(_) = failure {
                // Stripe redonnerait cette réponse sous la même clé, pendant un jour au moins.
                owed::next_try(&state.pool, &owed.payment).await?;
            }
            Err(failure.into())
        }
    }
}

/// Written as Stripe says it now. A refund seen failing for the first time owes the money again: its withdrawal is under
/// way again, the next try takes a new key (the old one would answer this refund), and we hear of it.
async fn keep(state: &BillingState, owed: &Owed, refund: &Refund) -> Result<Fate, sqlx::Error> {
    let fate = refund.fate();
    let mut tx = state.pool.begin().await?;
    let was = sqlx::query_scalar!("SELECT status FROM refunds WHERE refund = $1 FOR UPDATE", refund.id)
        .fetch_optional(&mut *tx)
        .await?;
    sqlx::query!(
        "INSERT INTO refunds (refund, payment, offer, cents, status) VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT (refund) DO UPDATE SET status = EXCLUDED.status, cents = EXCLUDED.cents",
        refund.id,
        owed.payment,
        owed.offer,
        refund.amount,
        fate.as_str()
    )
    .execute(&mut *tx)
    .await?;
    let fails_now = fate == Fate::Failed && was.as_deref() != Some(Fate::Failed.as_str());
    if fails_now {
        owed::next_try(&mut *tx, &owed.payment).await?;
        if let Some(departure) = owed.departure_id {
            departure::owed_again(&mut *tx, departure).await?;
        }
    }
    tx.commit().await?;
    if fails_now {
        tracing::error!(
            payment = owed.payment,
            refund = refund.id,
            "a refund failed: the money is owed again"
        );
        state.alerts.refund_owed(&owed.about(), &[RefundTrouble::CameBack]);
    }
    Ok(fate)
}

/// Read again: those that wait, and those that left lately, since Stripe may bring them back for 30 days and keeps one
/// waiting for 45. For one customer, after an event of Stripe; for everybody, at night.
pub async fn follow(state: &BillingState, stripe_id: Option<&str>) {
    let followed = match to_follow(&state.pool, stripe_id).await {
        Ok(followed) => followed,
        Err(error) => return tracing::error!(%error, "refunds to follow not read"),
    };
    for (refund, owed) in followed {
        let now = match state.stripe.refund_now(&refund).await {
            Ok(now) => now,
            Err(error) => {
                tracing::error!(payment = owed.payment, %error, "a refund was not read again");
                continue;
            }
        };
        if let Err(error) = keep(state, &owed, &now).await {
            tracing::error!(payment = owed.payment, %error, "a refund read again was not kept");
        }
    }
}

async fn to_follow(pool: &PgPool, stripe_id: Option<&str>) -> Result<Vec<(String, Owed)>, sqlx::Error> {
    let rows = sqlx::query!(
        "SELECT r.refund, o.payment, o.departure_id, o.offer, o.since
         FROM refunds r JOIN payments_owed o USING (payment)
         WHERE r.status <> 'failed' AND r.created_at > now() - interval '60 days'
           AND ($1::text IS NULL OR o.stripe_id = $1)",
        stripe_id
    )
    .fetch_all(pool)
    .await?;
    let followed = rows.into_iter().map(|row| {
        let owed = Owed {
            payment: row.payment,
            departure_id: row.departure_id,
            offer: row.offer,
            since: row.since,
        };
        (row.refund, owed)
    });
    Ok(followed.collect())
}

/// Paid for nothing (`sync`): a lifetime payment past the last place, a second subscription. Owed from now on, followed
/// as a withdrawal's, and we hear of what does not leave. `Err` only when it could not be written owed: then nothing
/// else may be done to it (its subscription stopped, nothing would say it is owed). Its refund never holds the reading:
/// the night asks again.
pub async fn paid_for_nothing(
    state: &BillingState,
    stripe_id: &str,
    payment: &str,
    offer: Offer,
) -> Result<(), BillingError> {
    let Some(owed) = owe_for_nothing(state, stripe_id, payment, offer).await? else {
        return Ok(());
    };
    let troubles: Vec<RefundTrouble> = match give_back(state, &owed).await {
        Ok(Standing::Settled | Standing::Waiting) => Vec::new(),
        Ok(Standing::Disputed) => vec![RefundTrouble::Disputed],
        Err(error) => {
            tracing::error!(payment, %error, "a payment for nothing was not given back: asked again tonight");
            trouble_of(&error, false).into_iter().collect()
        }
    };
    if !troubles.is_empty() {
        state.alerts.refund_owed(payment, &troubles);
    }
    Ok(())
}

/// `None` when nothing is left of it to give.
async fn owe_for_nothing(
    state: &BillingState,
    stripe_id: &str,
    payment: &str,
    offer: Offer,
) -> Result<Option<Owed>, BillingError> {
    if let Some(owed) = owed::find(&state.pool, payment).await? {
        return Ok(Some(owed));
    }
    let Some(paid) = state.stripe.payment(payment).await?.filter(|paid| paid.left > 0) else {
        return Ok(None);
    };
    let owing = Owing {
        payment,
        offer,
        cents: paid.left,
    };
    let mut conn = state.pool.acquire().await?;
    owed::add(&mut conn, None, stripe_id, &[owing], time::OffsetDateTime::now_utc()).await?;
    Ok(owed::find(&state.pool, payment).await?)
}

/// Every night: those given back for nothing that are not settled yet, told to us as a withdrawal's.
pub async fn settle_for_nothing(state: &BillingState) {
    let unsettled = match owed::unsettled(&state.pool, None).await {
        Ok(unsettled) => unsettled,
        Err(error) => return tracing::error!(%error, "payments owed for nothing not read"),
    };
    for owed in unsettled {
        let waits_too_long = time::OffsetDateTime::now_utc() - owed.since > WAITS_TOO_LONG;
        let troubles = match give_back(state, &owed).await {
            Ok(Standing::Settled) => continue,
            Ok(Standing::Waiting) if !waits_too_long => continue,
            Ok(Standing::Waiting) => vec![RefundTrouble::Waits],
            Ok(Standing::Disputed) => vec![RefundTrouble::Disputed],
            Err(error) => {
                tracing::error!(payment = owed.payment, %error, "a payment for nothing was not given back");
                trouble_of(&error, true).into_iter().collect()
            }
        };
        state.alerts.refund_owed(&owed.payment, &troubles);
    }
}

/// What an error tells us. Stripe that did not answer is told at night only: the next turn may well go through.
pub fn trouble_of(error: &BillingError, at_night: bool) -> Option<RefundTrouble> {
    match error {
        BillingError::Stripe(StripeFailure::RefundStuck) => Some(RefundTrouble::Stuck),
        BillingError::Stripe(StripeFailure::RefundFailed) => Some(RefundTrouble::CameBack),
        BillingError::Stripe(StripeFailure::Refused(status)) if StripeFailure::is_final(*status) => {
            Some(RefundTrouble::Refused)
        }
        _ => at_night.then_some(RefundTrouble::Unanswered),
    }
}
