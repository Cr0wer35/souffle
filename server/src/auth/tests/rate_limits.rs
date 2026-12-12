use std::net::{IpAddr, Ipv4Addr};
use std::time::{Duration, Instant};

use crate::auth::rate_limit::{RateLimiter, SignInLimits};

const IP: IpAddr = IpAddr::V4(Ipv4Addr::new(192, 0, 2, 1));
const OTHER_IP: IpAddr = IpAddr::V4(Ipv4Addr::new(192, 0, 2, 2));

#[test]
fn a_key_is_refused_past_its_limit_until_the_window_ends() {
    let limiter = RateLimiter::per_hour(2);
    let start = Instant::now();

    assert!(limiter.allow_at("a", start));
    assert!(limiter.allow_at("a", start));
    assert!(!limiter.allow_at("a", start + Duration::from_secs(10)));
    assert!(limiter.allow_at("b", start), "another key has its own count");
    assert!(limiter.allow_at("a", start + Duration::from_secs(3600)));
}

#[test]
fn links_are_limited_per_email_whatever_the_ip() {
    let limits = SignInLimits::new(2, 100);

    assert!(limits.allow("camille@example.fr", IP));
    assert!(limits.allow("camille@example.fr", OTHER_IP));
    assert!(!limits.allow("camille@example.fr", IP));
    assert!(limits.allow("dominique@example.fr", IP));
}

#[test]
fn links_are_limited_per_ip_whatever_the_email() {
    let limits = SignInLimits::new(100, 2);

    assert!(limits.allow("a@example.fr", IP));
    assert!(limits.allow("b@example.fr", IP));
    assert!(!limits.allow("c@example.fr", IP));
    assert!(limits.allow("c@example.fr", OTHER_IP));
}
