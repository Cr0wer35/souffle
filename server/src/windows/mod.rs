//! « Souffle sur Windows »: who wants an e-mail the day it exists. The site's form posts here, without script; a link in
//! one e-mail confirms (double opt-in), a link in every e-mail leaves. Depends on `auth` (the address, the secrets, the
//! limits of the day's e-mails) and on `email` through the `Mailer` trait; never on `http`.

pub mod phone;
pub mod routes;
pub mod waitlist;

use std::net::IpAddr;
use std::sync::Arc;

use sqlx::PgPool;

use crate::alert::Alerts;
use crate::auth::limits::SignInLimits;
use crate::email::Mailer;
use crate::rate_limit::RateLimiter;

/// From one network: enough for a household that mistypes, too few to fill the table.
pub const POSTS_PER_NETWORK_PER_HOUR: u32 = 10;
/// Confirmation e-mails to one mailbox: nobody's inbox is filled through this form.
pub const MAILS_PER_MAILBOX_PER_DAY: u32 = 3;

#[derive(Clone)]
pub struct WindowsState {
    pub pool: PgPool,
    pub mailer: Arc<dyn Mailer>,
    pub alerts: Alerts,
    /// The e-mails of the day, shared with sign-in.
    pub limits: Arc<SignInLimits>,
    /// Base of the links in the e-mail (this API), without a trailing slash.
    pub public_url: Arc<str>,
    /// Where the visitor is sent back (the public site), without a trailing slash.
    pub site_url: Arc<str>,
    networks: Arc<RateLimiter<IpAddr>>,
    mailboxes: Arc<RateLimiter<String>>,
}

impl WindowsState {
    pub fn new(
        pool: PgPool,
        mailer: Arc<dyn Mailer>,
        alerts: Alerts,
        limits: Arc<SignInLimits>,
        public_url: Arc<str>,
        site_url: Arc<str>,
    ) -> Self {
        Self {
            pool,
            mailer,
            alerts,
            limits,
            public_url,
            site_url,
            networks: Arc::new(RateLimiter::per_hour(POSTS_PER_NETWORK_PER_HOUR)),
            mailboxes: Arc::new(RateLimiter::per_day(MAILS_PER_MAILBOX_PER_DAY)),
        }
    }
}
