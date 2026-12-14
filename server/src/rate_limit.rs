//! Fixed-window limits, in memory: one API instance; a restart resets the counters.

use std::collections::HashMap;
use std::hash::Hash;
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

const MINUTE: Duration = Duration::from_secs(60);
const HOUR: Duration = Duration::from_secs(3600);
const DAY: Duration = Duration::from_secs(24 * 3600);

/// Past this many keys, ended windows are dropped: memory only holds the current ones.
const MAX_KEYS: usize = 10_000;

/// At most `limit` requests per key in each window. A key's window starts with its first request.
pub struct RateLimiter<K> {
    limit: u32,
    window: Duration,
    windows: Mutex<HashMap<K, Window>>,
}

struct Window {
    started: Instant,
    count: u32,
}

impl<K: Eq + Hash> RateLimiter<K> {
    pub fn per_minute(limit: u32) -> Self {
        Self::new(limit, MINUTE)
    }

    pub fn per_hour(limit: u32) -> Self {
        Self::new(limit, HOUR)
    }

    pub fn per_day(limit: u32) -> Self {
        Self::new(limit, DAY)
    }

    fn new(limit: u32, window: Duration) -> Self {
        Self {
            limit,
            window,
            windows: Mutex::new(HashMap::new()),
        }
    }

    /// Counts the request, unless the limit is reached.
    pub fn allow(&self, key: K) -> bool {
        self.allow_at(key, Instant::now())
    }

    fn allow_at(&self, key: K, now: Instant) -> bool {
        let mut windows = self.windows.lock().unwrap_or_else(PoisonError::into_inner);
        if windows.len() >= MAX_KEYS {
            windows.retain(|_, window| now.duration_since(window.started) < self.window);
        }
        let window = windows.entry(key).or_insert(Window { started: now, count: 0 });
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_key_is_refused_past_its_limit_until_the_window_ends() {
        let limiter = RateLimiter::per_hour(2);
        let start = Instant::now();

        assert!(limiter.allow_at("a", start));
        assert!(limiter.allow_at("a", start));
        assert!(!limiter.allow_at("a", start + Duration::from_secs(10)));
        assert!(limiter.allow_at("b", start), "another key has its own count");
        assert!(limiter.allow_at("a", start + HOUR));
    }
}
