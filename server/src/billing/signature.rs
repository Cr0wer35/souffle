//! Proof that an event comes from Stripe: an HMAC of its time and its exact bytes, checked before anything is read.

use hmac::{Hmac, KeyInit, Mac};
use sha2::Sha256;
use time::{Duration, OffsetDateTime};

/// Older, and it may be a copy somebody kept.
const TOLERANCE: Duration = Duration::minutes(5);

/// `STRIPE_WEBHOOK_SECRET`. No `Debug`: a stray `{:?}` would print it.
#[derive(Clone)]
pub struct WebhookSecret(Vec<u8>);

impl WebhookSecret {
    pub fn new(secret: &str) -> Self {
        Self(secret.as_bytes().to_vec())
    }

    /// `header` is `Stripe-Signature`: `t=…,v1=…`, with several `v1` while a secret is being changed. The other entries
    /// prove nothing and are skipped.
    pub fn signed(&self, header: &str, body: &[u8], now: OffsetDateTime) -> bool {
        let entries = || header.split(',').filter_map(|entry| entry.trim().split_once('='));
        let Some(at) = entries().find_map(|(name, value)| (name == "t").then_some(value)) else {
            return false;
        };
        let signed_at = at
            .parse()
            .ok()
            .and_then(|at| OffsetDateTime::from_unix_timestamp(at).ok());
        if !signed_at.is_some_and(|signed_at| (now - signed_at).abs() <= TOLERANCE) {
            return false;
        }
        let mut mac = Hmac::<Sha256>::new_from_slice(&self.0).expect("HMAC takes a key of any length");
        mac.update(at.as_bytes());
        mac.update(b".");
        mac.update(body);
        entries()
            .filter(|(name, _)| *name == "v1")
            .filter_map(|(_, value)| hex::decode(value).ok())
            .any(|signature| mac.clone().verify_slice(&signature).is_ok())
    }
}
