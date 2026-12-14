//! Who is an admin: a signed-in account whose mailbox is in `SOUFFLE_ADMIN_EMAILS`. No shared admin token.

use axum::extract::FromRequestParts;
use axum::http::request::Parts;

use super::AdminState;
use super::error::AdminError;
use crate::auth::account;
use crate::auth::address::Address;
use crate::auth::error::AuthError;
use crate::auth::session::SignedIn;

pub struct Admins(Vec<Address>);

impl Admins {
    /// From the comma-separated list of the configuration; an empty list makes nobody an admin.
    /// Returns the entry that is not an address.
    pub fn parse(list: &str) -> Result<Self, String> {
        let entries = list.split(',').map(str::trim).filter(|entry| !entry.is_empty());
        entries
            .map(|entry| Address::parse(entry).ok_or_else(|| entry.to_owned()))
            .collect::<Result<_, _>>()
            .map(Self)
    }

    /// Where the alerts go.
    pub fn emails(&self) -> Vec<String> {
        self.0.iter().map(|address| address.email.clone()).collect()
    }

    fn contains(&self, mailbox: &str) -> bool {
        self.0.iter().any(|address| address.mailbox == mailbox)
    }
}

/// A request from a signed-in admin; otherwise `signed_out` or `forbidden`.
pub struct Admin;

impl FromRequestParts<AdminState> for Admin {
    type Rejection = AdminError;

    async fn from_request_parts(parts: &mut Parts, state: &AdminState) -> Result<Self, Self::Rejection> {
        let signed_in = SignedIn::from_request_parts(parts, state).await?;
        let account = account::find(&state.pool, signed_in.account_id)
            .await?
            .ok_or(AuthError::SignedOut)?;
        if !state.admins.contains(&account.mailbox) {
            return Err(AdminError::Forbidden);
        }
        Ok(Self)
    }
}
