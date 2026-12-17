//! Answering a feedback from the back office: an e-mail to the account that wrote it, then the answer kept with the
//! feedback. Kept only once the e-mail has left; neither text is ever logged.

use serde::Serialize;
use time::OffsetDateTime;
use uuid::Uuid;

use super::AdminState;
use super::error::AdminError;
use crate::auth::error::AuthError;
use crate::auth::limits::LinkRefusal;
use crate::email::reply::reply_email;

/// Characters of an answer, after trimming.
pub const MAX_CHARS: usize = 5_000;

#[derive(Debug, Serialize)]
pub struct Reply {
    pub id: Uuid,
    pub body: String,
    #[serde(with = "time::serde::rfc3339")]
    pub sent_at: OffsetDateTime,
}

/// `body` is already trimmed and bounded. Unknown feedback: `NotFound`; without an account: `NoAddress`; no e-mail
/// left today: `RateLimited`; the mailer refuses: `Mail`. In each of these cases nothing is kept.
pub async fn send(state: &AdminState, feedback_id: Uuid, body: &str, sent_by: &str) -> Result<Reply, AdminError> {
    let feedback = sqlx::query!(
        r#"SELECT f.kind, f.message, a.email AS "email?"
         FROM feedback f LEFT JOIN accounts a ON a.id = f.account_id WHERE f.id = $1"#,
        feedback_id
    )
    .fetch_optional(&state.pool)
    .await?
    .ok_or(AdminError::NotFound)?;
    let to = feedback.email.ok_or(AdminError::NoAddress)?;
    if state.limits.mail() == Err(LinkRefusal::NoMailLeft) {
        return Err(AuthError::RateLimited.into());
    }
    // Une dictée signalée n'est jamais citée dans une réponse.
    let theirs = (feedback.kind != "dictation").then_some(feedback.message.as_str());
    let email = reply_email(&to, state.reply_to.as_deref(), body, theirs);
    state.mailer.send(&email).await?;
    let kept = sqlx::query!(
        "INSERT INTO feedback_replies (feedback_id, body, sent_by) VALUES ($1, $2, $3) RETURNING id, sent_at",
        feedback_id,
        body,
        sent_by
    )
    .fetch_one(&state.pool)
    .await?;
    Ok(Reply {
        id: kept.id,
        body: body.to_owned(),
        sent_at: kept.sent_at,
    })
}
