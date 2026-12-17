//! What the forms of the public site share: posted by a browser, without script nor app version. A body that is not a small
//! form gets the API's error; everything else is a 303 to a page of the site.

use std::net::IpAddr;
use std::sync::Arc;

use axum::extract::rejection::FormRejection;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Redirect, Response};
use serde::Deserialize;

use super::address::Address;
use super::error::AuthError;
use super::limits::network;
use super::secret;
use crate::rate_limit::RateLimiter;

/// A few short fields: anything bigger is not a form of the site.
pub const BODY_MAX: usize = 4096;
/// From one network: enough for a household that mistypes, too few to fill a table.
pub const POSTS_PER_NETWORK_PER_HOUR: u32 = 10;
/// E-mails to one mailbox: nobody's inbox is filled through a form.
pub const MAILS_PER_MAILBOX_PER_DAY: u32 = 3;
/// E-mails to one mailbox asked from many networks (`FormLimits::mail_from`): a stranger who used up those of one network
/// does not take the owner's, and nobody fills an inbox from ten places.
pub const MAILS_PER_MAILBOX_FROM_ALL_NETWORKS_PER_DAY: u32 = 10;

/// One per form.
#[derive(Clone)]
pub struct FormLimits {
    networks: Arc<RateLimiter<IpAddr>>,
    mailboxes: Arc<RateLimiter<String>>,
    mailboxes_by_network: Arc<RateLimiter<(String, IpAddr)>>,
    mailboxes_from_all: Arc<RateLimiter<String>>,
}

impl Default for FormLimits {
    fn default() -> Self {
        Self {
            networks: Arc::new(RateLimiter::per_hour(POSTS_PER_NETWORK_PER_HOUR)),
            mailboxes: Arc::new(RateLimiter::per_day(MAILS_PER_MAILBOX_PER_DAY)),
            mailboxes_by_network: Arc::new(RateLimiter::per_day(MAILS_PER_MAILBOX_PER_DAY)),
            mailboxes_from_all: Arc::new(RateLimiter::per_day(MAILS_PER_MAILBOX_FROM_ALL_NETWORKS_PER_DAY)),
        }
    }
}

impl FormLimits {
    pub fn post(&self, ip: IpAddr) -> bool {
        self.networks.allow(network(ip))
    }

    pub fn mail_to(&self, address: &Address) -> bool {
        self.mailboxes.allow(address.mailbox.clone())
    }

    /// Counted for that mailbox from that network, and from all of them.
    pub fn mail_from(&self, address: &Address, ip: IpAddr) -> bool {
        let mailbox = address.mailbox.clone();
        self.mailboxes_by_network.allow((mailbox.clone(), network(ip))) && self.mailboxes_from_all.allow(mailbox)
    }
}

/// `path` may carry a fragment: the page shows the message it names (`:target`, no script).
pub fn land(site_url: &str, path: &str) -> Response {
    Redirect::to(&format!("{site_url}{path}")).into_response()
}

/// Hidden from people, filled by robots.
pub fn is_robot(website: Option<&str>) -> bool {
    website.is_some_and(|website| !website.trim().is_empty())
}

/// The API's own answer: this was no browser filling a form of the site.
pub fn not_a_form(rejection: &FormRejection) -> Response {
    if rejection.status() == StatusCode::PAYLOAD_TOO_LARGE {
        return StatusCode::PAYLOAD_TOO_LARGE.into_response();
    }
    // Pas le texte de serde : il pourrait citer ce qui a été envoyé.
    AuthError::InvalidRequest("expected the form of the site".to_owned()).into_response()
}

/// The secret of a link, in its address and in the form of its page.
#[derive(Deserialize)]
pub struct TokenField {
    token: Option<String>,
}

impl TokenField {
    pub fn valid(self) -> Option<String> {
        self.token.filter(|token| secret::is_token(token))
    }
}
