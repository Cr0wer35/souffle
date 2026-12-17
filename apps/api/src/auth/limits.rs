//! How often one address, one network and everyone together may ask for a link, try to sign in or open an account.

use std::net::{IpAddr, Ipv6Addr};

use super::address::Address;
use crate::rate_limit::RateLimiter;

/// Set by `http::client_ip` on every request.
#[derive(Debug, Clone, Copy)]
pub struct ClientIp(pub IpAddr);

/// From the configuration (`SOUFFLE_LINKS_PER_*`, `SOUFFLE_MAILS_PER_DAY`…).
#[derive(Debug, Clone)]
pub struct SignInCaps {
    pub links_per_email_per_hour: u32,
    pub links_per_ip_per_hour: u32,
    pub links_per_ip_per_day: u32,
    /// Everyone together: the free plan of Brevo stops at 300 a day.
    pub mails_per_day: u32,
    pub sign_ins_per_ip_per_hour: u32,
    pub new_accounts_per_ip_per_day: u32,
}

pub struct SignInLimits {
    links_per_mailbox: RateLimiter<String>,
    links_per_ip_hourly: RateLimiter<IpAddr>,
    links_per_ip_daily: RateLimiter<IpAddr>,
    mails: RateLimiter<()>,
    sign_ins_per_ip: RateLimiter<IpAddr>,
    new_accounts_per_ip: RateLimiter<IpAddr>,
}

#[derive(Debug, PartialEq, Eq)]
pub enum LinkRefusal {
    /// This address or this network asks too often.
    TooOften,
    /// Every e-mail of the day has been sent, whoever asked: nobody new can sign in.
    NoMailLeft,
}

impl SignInLimits {
    pub fn new(caps: &SignInCaps) -> Self {
        Self {
            links_per_mailbox: RateLimiter::per_hour(caps.links_per_email_per_hour),
            links_per_ip_hourly: RateLimiter::per_hour(caps.links_per_ip_per_hour),
            links_per_ip_daily: RateLimiter::per_day(caps.links_per_ip_per_day),
            mails: RateLimiter::per_day(caps.mails_per_day),
            sign_ins_per_ip: RateLimiter::per_hour(caps.sign_ins_per_ip_per_hour),
            new_accounts_per_ip: RateLimiter::per_day(caps.new_accounts_per_ip_per_day),
        }
    }

    /// The aliases of one mailbox count together. What is refused here takes nothing from the e-mails of the day.
    pub fn link(&self, address: &Address, ip: IpAddr) -> Result<(), LinkRefusal> {
        if !self.asks(address, ip) {
            return Err(LinkRefusal::TooOften);
        }
        self.mail()
    }

    /// The first half of `link`, for a request that may send nothing.
    pub fn asks(&self, address: &Address, ip: IpAddr) -> bool {
        let ip = network(ip);
        self.links_per_ip_hourly.allow(ip)
            && self.links_per_ip_daily.allow(ip)
            && self.links_per_mailbox.allow(address.mailbox.clone())
    }

    /// The second half: one e-mail of the day.
    pub fn mail(&self) -> Result<(), LinkRefusal> {
        if self.mails.allow(()) {
            Ok(())
        } else {
            Err(LinkRefusal::NoMailLeft)
        }
    }

    pub fn sign_in(&self, ip: IpAddr) -> bool {
        self.sign_ins_per_ip.allow(network(ip))
    }

    pub fn new_account(&self, ip: IpAddr) -> bool {
        self.new_accounts_per_ip.allow(network(ip))
    }
}

/// One subscriber usually holds a whole IPv6 /64: its addresses count as one.
pub(crate) fn network(ip: IpAddr) -> IpAddr {
    match ip {
        IpAddr::V4(_) => ip,
        IpAddr::V6(v6) => match v6.to_ipv4_mapped() {
            Some(v4) => IpAddr::V4(v4),
            None => IpAddr::V6(Ipv6Addr::from_bits(v6.to_bits() & !u128::from(u64::MAX))),
        },
    }
}
