//! Fixed-window limits on sign-in link requests, per e-mail and per client IP.
//! In memory: one API instance; a restart resets the counters, which the 15-minute links tolerate.

use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

/// Set by `http::client_ip` on every request.
#[derive(Debug, Clone, Copy)]
pub struct ClientIp(pub IpAddr);

/// Past this many keys, ended windows are dropped: memory only holds the current hour.
const MAX_KEYS: usize = 10_000;

pub struct RateLimiter {
    limit: u32,
    window: Duration,
    windows: Mutex<HashMap<String, Window>>,
}

struct Window {
    started: Instant,
    count: u32,
}

impl RateLimiter {
    pub fn per_hour(limit: u32) -> Self {
        Self {
            limit,
            window: Duration::from_secs(3600),
            windows: Mutex::new(HashMap::new()),
        }
    }

    pub fn allow(&self, key: &str) -> bool {
        self.allow_at(key, Instant::now())
    }

    pub(crate) fn allow_at(&self, key: &str, now: Instant) -> bool {
        let mut windows = self.windows.lock().unwrap_or_else(PoisonError::into_inner);
        if windows.len() >= MAX_KEYS {
            windows.retain(|_, window| now.duration_since(window.started) < self.window);
        }
        let window = windows
            .entry(key.to_owned())
            .or_insert(Window { started: now, count: 0 });
        if now.duration_since(window.started) >= self.window {
            *window = Window { started: now, count: 0 };
        }
        if window.count >= self.limit {
            return false;
        }
        window.count += 1;
        true
    }
}

pub struct SignInLimits {
    per_email: RateLimiter,
    per_ip: RateLimiter,
}

impl SignInLimits {
    pub fn new(per_email_per_hour: u32, per_ip_per_hour: u32) -> Self {
        Self {
            per_email: RateLimiter::per_hour(per_email_per_hour),
            per_ip: RateLimiter::per_hour(per_ip_per_hour),
        }
    }

    /// Counts the request against both limits; refused if either is reached.
    pub fn allow(&self, email: &str, ip: IpAddr) -> bool {
        self.per_ip.allow(&ip.to_string()) && self.per_email.allow(email)
    }
}
