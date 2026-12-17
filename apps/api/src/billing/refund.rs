//! Money given back, the only place that asks Stripe for it: payment by payment (`owed`). What is owed is all that was
//! paid: a payment is settled once Stripe has nothing left of it, beyond what the bank took back and what was settled
//! by hand. Every refund Stripe has of it is kept (`refunds`), whoever asked for it and whenever, and followed until
//! the money arrives. A refund that left can come back weeks later, when the card was closed; one that waits on our
//! balance can wait 45 days, then fail: its amount is owed again. A payment whose refunds failed twice, or that Stripe
//! refuses to give back, is blocked: ours to settle by hand, and never asked of Stripe again unless we say so.

use sqlx::PgPool;
use time::Duration;

use super::BillingState;
use super::departure;
use super::error::{BillingError, StripeFailure};
use super::offer::Offer;
use super::owed::{self, Owed, Owing};
use super::stripe::{Disputed, Fate, PaymentRead, Refund};
use crate::alert::RefundTrouble;

/// Two refunds of a payment failed: the money goes back another way, by us.
const MOST_FAILED: i64 = 2;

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

/// One turn for one payment. It is read first, in one answer of Stripe: what is left of it, its refunds, its dispute.
/// A turn that could not read it writes nothing at all, no block and no dispute: nothing is known of it, so nothing is
/// settled by hand, and it leaves by itself once it is read again. A turn that read it keeps what Stripe says of it,
/// then asks for a refund if nothing is on its way and the payment is not blocked; one Stripe refuses for good, or that finds the
/// refund stuck, blocks the payment: from then on the api never asks Stripe for it again by itself, it only reads and
/// tells.
pub async fn give_back(state: &BillingState, owed: &Owed) -> Result<Standing, BillingError> {
    let read = state.stripe.payment(&owed.payment).await.map_err(unread)?;
    let standing = match &read {
        Some(read) => once_read(state, owed, read).await,
        // Il n'a rien pris : Stripe n'a rien à en rendre.
        None => Err(StripeFailure::RefundStuck.into()),
    };
    let trouble = standing.as_ref().map_err(|error| trouble_of(error, false));
    if let Err(Some(RefundTrouble::Stuck | RefundTrouble::Refused)) = trouble {
        owed::blocked(&state.pool, &owed.payment).await?;
    }
    standing
}

/// The payment could not be read. Refused for good, it is said as such: not the refusal of a refund, which blocks.
fn unread(failure: StripeFailure) -> StripeFailure {
    match failure {
        StripeFailure::Refused(status) if StripeFailure::is_final(status) => StripeFailure::PaymentHidden(status),
        other => other,
    }
}

/// The rest of a turn, once the payment is read: only this turn knows whether the bank holds it, or let it go.
async fn once_read(state: &BillingState, owed: &Owed, read: &PaymentRead) -> Result<Standing, BillingError> {
    let paid = &read.payment;
    let is_held = paid.disputes.worst == Disputed::Open;
    owed::disputed(&state.pool, &owed.payment, is_held).await?;
    keep_all(state, owed, read).await?;
    if paid.disputes.lost_cents > 0 {
        // Ce que la banque a rendu, pour son montant seulement : le reste est encore à nous de le rendre.
        owed::taken_back(&state.pool, &owed.payment, paid.disputes.lost_cents).await?;
    }
    if let Some(standing) = known(&state.pool, owed).await? {
        return Ok(standing);
    }
    // Une simple question de la banque ne retient rien : un remboursement entier y répond (Stripe, « How disputes work »).
    if is_held {
        return Ok(Standing::Disputed);
    }
    let stands = owed::standing(&state.pool, &owed.payment).await?;
    let most_failed = if stands.was_retried { 1 } else { MOST_FAILED };
    // Ce qui reste dû d'après notre table, jamais plus que ce que Stripe a encore du paiement.
    let cents = stands.left_cents.min(paid.left_to_give());
    // Bloqué ou réglé en partie à la main : plus rien n'est demandé à Stripe sans nous (`deploy/support.sh`).
    if stands.asks_no_more || stands.failed >= most_failed || cents <= 0 {
        return Err(StripeFailure::RefundStuck.into());
    }
    ask(state, owed, cents).await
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

/// What Stripe says of the payment, kept here: every refund it has of it, ours (one whose answer was lost too), made
/// by hand in the dashboard, made before it was owed, each as it stands now; then all that was paid. From then on what
/// is owed is all that was paid, and the refunds table says what went back of it: one made before that fails is owed
/// again like any other. The refunds first: until what was paid is written, what is owed stays what the reading it was
/// written from had left of it.
async fn keep_all(state: &BillingState, owed: &Owed, read: &PaymentRead) -> Result<(), sqlx::Error> {
    for refund in &read.refunds {
        keep(state, owed, refund).await?;
    }
    owed::paid(&state.pool, &owed.payment, read.payment.paid).await
}

/// For that amount, said: what is still owed, never all that Stripe has left of the payment. A new key after an error
/// or a failure, the try kept with the payment, and for another amount.
async fn ask(state: &BillingState, owed: &Owed, cents: i64) -> Result<Standing, BillingError> {
    let key = format!(
        "refund-{}-{}-{cents}",
        owed.payment,
        owed::refund_try(&state.pool, &owed.payment).await?
    );
    match state.stripe.refund(&owed.payment, cents, &key).await {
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
    let fails_now = fate == Fate::Failed
        && match was.as_deref() {
            Some(was) => was != Fate::Failed.as_str(),
            // Vu pour la première fois : fait avant la demande, il avait échoué avant elle, ce n'est pas une nouvelle.
            None => !owed::was_before(&mut *tx, &owed.payment, &refund.id).await?,
        };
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
/// waiting for 45; for 60 days from the turn that first kept each, the ones made before the payment was owed too. For
/// one customer, after an event of Stripe; for everybody, at night.
///
/// One made before the payment was owed holds nothing of it, so the request ends while it waits: at night, past
/// `WAITS_TOO_LONG`, it is told by itself, under its payment. Those of the request are told with it.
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
    if stripe_id.is_some() {
        return;
    }
    match owed::waits_behind(&state.pool, WAITS_TOO_LONG).await {
        Ok(payments) => {
            for payment in payments {
                state.alerts.refund_owed(&payment, &[RefundTrouble::Waits]);
            }
        }
        Err(error) => tracing::error!(%error, "refunds that wait behind a settled payment not read"),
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
    let Some(read) = state
        .stripe
        .payment(payment)
        .await?
        .filter(|read| read.payment.left_to_give() > 0)
    else {
        return Ok(None);
    };
    let before = read.refund_ids();
    let owing = Owing {
        payment,
        offer,
        cents: read.payment.left,
        taken_back_cents: read.payment.disputes.lost_cents,
        refunds_before: Some(&before),
    };
    let mut conn = state.pool.acquire().await?;
    owed::add(&mut conn, None, stripe_id, &[owing], time::OffsetDateTime::now_utc()).await?;
    Ok(owed::find(&state.pool, payment).await?)
}

/// Those given back for nothing that are not settled yet, told to us as a withdrawal's: every night for everybody
/// (`None`), and for one customer after Stripe's word (a dispute opened is then known at once).
pub async fn settle_for_nothing(state: &BillingState, only: Option<&str>) {
    let unsettled = match owed::unsettled_for_nothing(&state.pool, only).await {
        Ok(unsettled) => unsettled,
        Err(error) => return tracing::error!(%error, "payments owed for nothing not read"),
    };
    let at_night = only.is_none();
    for owed in unsettled {
        let waits_too_long = at_night && time::OffsetDateTime::now_utc() - owed.since > WAITS_TOO_LONG;
        let troubles = match give_back(state, &owed).await {
            Ok(Standing::Settled) => continue,
            Ok(Standing::Waiting) if !waits_too_long => continue,
            Ok(Standing::Waiting) => vec![RefundTrouble::Waits],
            Ok(Standing::Disputed) => vec![RefundTrouble::Disputed],
            Err(error) => {
                tracing::error!(payment = owed.payment, %error, "a payment for nothing was not given back");
                trouble_of(&error, at_night).into_iter().collect()
            }
        };
        if !troubles.is_empty() {
            state.alerts.refund_owed(&owed.payment, &troubles);
        }
    }
}

/// What an error tells us. Stripe that did not answer is told at night only: the next turn may well go through.
pub fn trouble_of(error: &BillingError, at_night: bool) -> Option<RefundTrouble> {
    match error {
        BillingError::Stripe(StripeFailure::RefundStuck) => Some(RefundTrouble::Stuck),
        BillingError::Stripe(StripeFailure::RefundFailed) => Some(RefundTrouble::CameBack),
        BillingError::Stripe(StripeFailure::PaymentHidden(_)) => Some(RefundTrouble::Hidden),
        BillingError::Stripe(StripeFailure::Refused(status)) if StripeFailure::is_final(*status) => {
            Some(RefundTrouble::Refused)
        }
        _ => at_night.then_some(RefundTrouble::Unanswered),
    }
}
