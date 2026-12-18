//! What outlives a deleted account: the end of its trial, its block, and its random id, under a keyed hash of its
//! mailbox. Without it, deleting an account and signing in again would bring fifteen new days. The key stays out of the
//! database: a stolen dump does not tell who had an account.

use hmac::{Hmac, KeyInit, Mac};
use sha2::Sha256;
use sqlx::PgConnection;
use time::OffsetDateTime;
use uuid::Uuid;

use super::account::Account;

/// `SOUFFLE_TRIAL_HISTORY_KEY`. No `Debug`: a stray `{:?}` would print it.
#[derive(Clone)]
pub struct HistoryKey(Vec<u8>);

impl HistoryKey {
    /// A shorter key could be found by trying.
    pub const MIN_CHARS: usize = 32;

    /// `None` when it is too short.
    pub fn new(key: &str) -> Option<Self> {
        (key.len() >= Self::MIN_CHARS).then(|| Self(key.as_bytes().to_vec()))
    }

    /// `HMAC-SHA256(key, message)`: what another module keeps out of reach of a stolen dump. The address of a trial
    /// has no prefix (its values were made so); every newer use puts its own (`progress-app:`), so no two uses meet.
    pub fn mac(&self, message: &[u8]) -> [u8; 32] {
        let mut mac = Hmac::<Sha256>::new_from_slice(&self.0).expect("HMAC takes a key of any length");
        mac.update(message);
        mac.finalize().into_bytes().into()
    }

    fn hash(&self, mailbox: &str) -> Vec<u8> {
        self.mac(mailbox.as_bytes()).to_vec()
    }
}

pub struct Past {
    pub account_id: Uuid,
    pub trial_ends_at: OffsetDateTime,
    pub blocked_at: Option<OffsetDateTime>,
}

/// Locked until the end of the transaction: two sign-ins at once do not both open the returning account.
pub async fn recall(conn: &mut PgConnection, key: &HistoryKey, mailbox: &str) -> Result<Option<Past>, sqlx::Error> {
    sqlx::query_as!(
        Past,
        "SELECT account_id, trial_ends_at, blocked_at FROM trial_history WHERE mailbox_hash = $1 FOR UPDATE",
        key.hash(mailbox)
    )
    .fetch_optional(conn)
    .await
}

pub async fn remember(conn: &mut PgConnection, key: &HistoryKey, account: &Account) -> Result<(), sqlx::Error> {
    sqlx::query!(
        "INSERT INTO trial_history (mailbox_hash, account_id, trial_ends_at, blocked_at) VALUES ($1, $2, $3, $4)
         ON CONFLICT (mailbox_hash) DO UPDATE SET account_id = EXCLUDED.account_id,
             trial_ends_at = EXCLUDED.trial_ends_at, blocked_at = EXCLUDED.blocked_at, deleted_at = now()",
        key.hash(&account.mailbox),
        account.id,
        account.trial_ends_at,
        account.blocked_at
    )
    .execute(conn)
    .await?;
    Ok(())
}

/// Written in the privacy notice: three years after the end of the trial, or of the block when it is later. One day
/// less here, for a purge once a day.
pub async fn forget_old(pool: &sqlx::PgPool) -> Result<u64, sqlx::Error> {
    let deleted = sqlx::query!(
        "DELETE FROM trial_history
         WHERE greatest(trial_ends_at, coalesce(blocked_at, trial_ends_at)) < now() - interval '3 years' + interval '1 day'"
    )
    .execute(pool)
    .await?;
    Ok(deleted.rows_affected())
}

#[cfg(test)]
mod tests {
    use super::HistoryKey;

    /// The hashes already kept must stay the same: another value gives every deleted account a new trial.
    #[test]
    fn a_mailbox_hashes_as_it_always_did() {
        let key = HistoryKey::new("a-key-for-the-tests-of-32-characters").unwrap();
        assert_eq!(
            hex::encode(key.hash("camille@example.fr")),
            "7488b8d665c16271e5534bd02dfc2be5679c21b65685d774c39fb507b9002b8a"
        );
    }
}
