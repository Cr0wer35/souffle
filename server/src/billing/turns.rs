//! One at a time for an account: opening a payment page and leaving both ask Stripe what is there, then act on it. In
//! memory, as `rate_limit`: one API instance. Nothing of the database is held while waiting.

use std::collections::HashMap;
use std::sync::{Arc, Mutex, PoisonError};

use tokio::sync::{Mutex as Turn, OwnedMutexGuard};
use uuid::Uuid;

#[derive(Default)]
pub struct Turns(Mutex<HashMap<Uuid, Arc<Turn<()>>>>);

impl Turns {
    /// Waits for its turn, kept until the guard is dropped.
    pub async fn of(&self, account_id: Uuid) -> OwnedMutexGuard<()> {
        let turn = {
            let mut turns = self.0.lock().unwrap_or_else(PoisonError::into_inner);
            // Un tour que personne ne tient ni n'attend ne sert plus.
            turns.retain(|_, turn| Arc::strong_count(turn) > 1);
            turns.entry(account_id).or_default().clone()
        };
        turn.lock_owned().await
    }
}
