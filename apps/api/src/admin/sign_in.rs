//! Signing in to the back office with a code by e-mail, for the addresses of `SOUFFLE_ADMIN_EMAILS`. Nothing in the
//! answers, nor their time, says which addresses these are; nobody gets an account here.

use uuid::Uuid;

use super::AdminState;
use super::web_session;
use crate::auth::address::Address;
use crate::auth::error::AuthError;
use crate::auth::limits::LinkRefusal;
use crate::auth::magic_link::{self, Proof};
use crate::email::sign_in::admin_code_email;

#[derive(Debug, thiserror::Error)]
enum CodeNotSent {
    #[error("no e-mail left for today")]
    NoMailLeft,
    #[error("{0}")]
    Mail(#[from] crate::email::MailError),
    #[error("{0}")]
    Database(#[from] sqlx::Error),
}

/// Answers before the e-mail leaves: the time it takes would tell an admin's address from another.
pub fn send_code(state: &AdminState, address: Address) -> Uuid {
    let request_id = Uuid::new_v4();
    if state.admins.contains(&address.mailbox) {
        let state = state.clone();
        tokio::spawn(async move {
            if let Err(error) = issue_and_send(&state, &address, request_id).await {
                tracing::error!(error = %error, "back office code not sent");
            }
        });
    }
    request_id
}

async fn issue_and_send(state: &AdminState, address: &Address, request_id: Uuid) -> Result<(), CodeNotSent> {
    if state.limits.mail() == Err(LinkRefusal::NoMailLeft) {
        return Err(CodeNotSent::NoMailLeft);
    }
    let issued = magic_link::issue(&state.pool, address, request_id).await?;
    state
        .mailer
        .send(&admin_code_email(&address.email, &issued.code))
        .await?;
    Ok(())
}

/// The `Set-Cookie` of the new session. Someone who is not an admin hears what a wrong code hears.
pub async fn open_with_code(state: &AdminState, request_id: Uuid, code: String) -> Result<String, AuthError> {
    let address = magic_link::redeem(&state.pool, &Proof::Code { request_id, code }).await?;
    if !state.admins.contains(&address.mailbox) {
        return Err(AuthError::InvalidCode);
    }
    Ok(web_session::open(&state.pool, &address.mailbox).await?)
}
