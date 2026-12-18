//! Random secrets and their hashes. Only `digest(secret)` is ever stored.

use sha2::{Digest, Sha256};

/// 256 random bits, hex-encoded: sign-in links and sessions.
pub fn random_token() -> String {
    hex::encode(random_bytes())
}

/// 256 random bits.
pub fn random_bytes() -> [u8; 32] {
    let mut bytes = [0u8; 32];
    getrandom::fill(&mut bytes).expect("the OS random generator is available");
    bytes
}

/// Six digits, uniform (draws above the last full million are discarded).
pub fn random_code() -> String {
    const LIMIT: u32 = u32::MAX - (u32::MAX % 1_000_000);
    loop {
        let draw = getrandom::u32().expect("the OS random generator is available");
        if draw < LIMIT {
            return format!("{:06}", draw % 1_000_000);
        }
    }
}

pub fn digest(secret: &str) -> Vec<u8> {
    Sha256::digest(secret.as_bytes()).to_vec()
}

pub fn is_token(candidate: &str) -> bool {
    candidate.len() == 64 && candidate.bytes().all(|byte| byte.is_ascii_hexdigit())
}
