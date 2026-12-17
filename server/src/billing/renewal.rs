//! The notice before a yearly renewal: the code de la consommation (L. 215-1) wants it written between three months and one
//! month before the last day to refuse. Sent two months ahead, which leaves thirty nights to try again.

use uuid::Uuid;

use super::offer::Offer;
use super::{BillingState, LAW_MAIL_TAKEN_FOR};
use crate::alert::Alert;
use crate::email::billing::renewal_email;

/// Every night, after Stripe was read again: whoever stopped is not told.
pub async fn announce(state: &BillingState) {
    let due = sqlx::query_scalar!(
        r#"SELECT account_id AS "account_id!" FROM customers WHERE account_id IS NOT NULL AND offer = 'year'
               AND state = 'active' AND lifetime_at IS NULL
               AND ends_at BETWEEN now() + interval '1 month' AND now() + interval '2 months'
               AND (renewal_noticed_for IS NULL OR renewal_noticed_for < ends_at - interval '6 months')"#
    )
    .fetch_all(&state.pool)
    .await;
    let due = match due {
        Ok(due) => due,
        Err(error) => return tracing::error!(%error, "yearly renewals not read"),
    };
    for account_id in due {
        if let Err(error) = announce_to(state, account_id).await {
            tracing::error!(%account_id, %error, "a yearly renewal was not announced: tried again tomorrow");
        }
    }
}

/// Taken before it leaves, written once it left, for the period that ends then: never twice. Six months tell one year
/// from the next even when Stripe moves the end by some days.
async fn announce_to(state: &BillingState, account_id: Uuid) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let taken = sqlx::query!(
        r#"UPDATE customers c SET renewal_notice_taken_at = now() FROM accounts a
           WHERE a.id = c.account_id AND a.id = $1
             AND (c.renewal_noticed_for IS NULL OR c.renewal_noticed_for < c.ends_at - interval '6 months')
             AND (c.renewal_notice_taken_at IS NULL OR c.renewal_notice_taken_at < now() - $2::text::interval)
           RETURNING a.email, c.ends_at AS "ends_at!", c.ends_at AT TIME ZONE 'Europe/Paris' AS "renews_at!""#,
        account_id,
        LAW_MAIL_TAKEN_FOR
    )
    .fetch_optional(&state.pool)
    .await?;
    let Some(taken) = taken else {
        return Ok(());
    };
    // Compté parmi ceux du jour, jamais refusé : la loi le veut.
    let _ = state.limits.mail();
    let email = renewal_email(&taken.email, Offer::Year.cents(), taken.renews_at, &state.site_url);
    let sent = state.mailer.send(&email).await;
    sqlx::query!(
        "UPDATE customers SET renewal_notice_taken_at = NULL,
             renewal_noticed_for = CASE WHEN $2 THEN $3 ELSE renewal_noticed_for END
         WHERE account_id = $1",
        account_id,
        sent.is_ok(),
        taken.ends_at
    )
    .execute(&state.pool)
    .await?;
    if sent.is_err() {
        state.alerts.raise(Alert::LawMailNotSent);
    }
    Ok(sent?)
}
