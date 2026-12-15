//! The notice before a yearly renewal: the code de la consommation (L. 215-1) wants it written between three months and one
//! month before the last day to refuse. Sent two months ahead, which leaves thirty nights to try again.

use uuid::Uuid;

use super::BillingState;
use super::offer::Offer;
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

/// Claimed before it leaves, for the period that ends then: never written twice. Six months tell one year from the next
/// even when Stripe moves the end by some days.
async fn announce_to(state: &BillingState, account_id: Uuid) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let claimed = sqlx::query!(
        r#"UPDATE customers c SET renewal_noticed_for = c.ends_at FROM accounts a
           WHERE a.id = c.account_id AND a.id = $1
             AND (c.renewal_noticed_for IS NULL OR c.renewal_noticed_for < c.ends_at - interval '6 months')
           RETURNING a.email, c.ends_at AT TIME ZONE 'Europe/Paris' AS "renews_at!""#,
        account_id
    )
    .fetch_optional(&state.pool)
    .await?;
    let Some(claimed) = claimed else {
        return Ok(());
    };
    // Compté parmi ceux du jour, jamais refusé : la loi le veut.
    let _ = state.limits.mail();
    let email = renewal_email(&claimed.email, Offer::Year.cents(), claimed.renews_at, &state.site_url);
    let Err(failure) = state.mailer.send(&email).await else {
        return Ok(());
    };
    sqlx::query!(
        "UPDATE customers SET renewal_noticed_for = NULL WHERE account_id = $1",
        account_id
    )
    .execute(&state.pool)
    .await?;
    Err(failure.into())
}
