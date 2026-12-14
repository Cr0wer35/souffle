//! At most a few `/v1/messages` calls running at once per account. Text is checked against the day's budget
//! before a call, not reserved: this cap bounds what simultaneous calls can spend past the budget.
//! In memory: one API instance; a restart forgets calls that died with it.

use std::collections::HashMap;
use std::sync::{Arc, Mutex, PoisonError};
use std::time::Duration;

use uuid::Uuid;

pub const MAX_TEXT_CALLS: u32 = 2;

#[derive(Default)]
pub struct InFlight {
    calls: Arc<Mutex<HashMap<Uuid, u32>>>,
}

/// Held for the length of a call; dropping it frees the slot, whatever the outcome.
pub struct Slot {
    calls: Arc<Mutex<HashMap<Uuid, u32>>>,
    account_id: Uuid,
}

impl InFlight {
    /// `None` when the account already has `MAX_TEXT_CALLS` running.
    pub fn take(&self, account_id: Uuid) -> Option<Slot> {
        let mut calls = self.calls.lock().unwrap_or_else(PoisonError::into_inner);
        let running = calls.entry(account_id).or_insert(0);
        if *running >= MAX_TEXT_CALLS {
            return None;
        }
        *running += 1;
        Some(Slot {
            calls: self.calls.clone(),
            account_id,
        })
    }

    /// Returns once no call is running: the server stops after the last one is counted.
    pub async fn finished(&self) {
        while !self.calls.lock().unwrap_or_else(PoisonError::into_inner).is_empty() {
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
    }
}

impl Drop for Slot {
    fn drop(&mut self) {
        let mut calls = self.calls.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(running) = calls.get_mut(&self.account_id) {
            *running -= 1;
            if *running == 0 {
                calls.remove(&self.account_id);
            }
        }
    }
}
