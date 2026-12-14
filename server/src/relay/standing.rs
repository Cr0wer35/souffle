//! Whether one account may make one more call: its access, its day, then the budget shared by the accounts that do not
//! pay. Read before any provider call.

use sqlx::PgConnection;
use time::OffsetDateTime;
use uuid::Uuid;

use super::RelayState;
use super::error::RelayError;
use crate::alert::Alert;
use crate::auth::account::{self, Account};
use crate::usage::access::{Access, Allowances};
use crate::usage::budget;
use crate::usage::quota::{Limits, Refusal, Today};
use crate::usage::record::Status;
use crate::usage::today;

pub struct Standing {
    access: Access,
    today: Today,
    unpaid_today: u64,
}

impl Standing {
    pub async fn read(conn: &mut PgConnection, account: &Account, now: OffsetDateTime) -> Result<Self, sqlx::Error> {
        Ok(Self {
            access: account.access(now),
            today: today::read(conn, account.id, now).await?,
            unpaid_today: budget::spent_today(conn, now).await?,
        })
    }

    /// `decide` applies the account's own limits. The shared budget comes last: an account that has used its day is
    /// told so, not that Souffle is full.
    pub fn decide<T>(
        &self,
        allowances: &Allowances,
        decide: impl FnOnce(&Limits, &Today) -> Result<T, Refusal>,
    ) -> Result<T, Refusal> {
        let allowed = decide(self.access.limits(allowances)?, &self.today)?;
        if self.unpaid_today >= allowances.unpaid_daily_microdollars {
            return Err(Refusal::FreeBudgetReached {
                resets_at: self.today.resets_at,
            });
        }
        Ok(allowed)
    }
}

/// The account of a live session, locked until the end of the transaction. La session vient d'être lue et part avec le
/// compte : un compte absent ici vient d'être supprimé.
pub async fn locked_account(conn: &mut PgConnection, id: Uuid) -> Result<Account, RelayError> {
    Ok(account::find_for_update(conn, id)
        .await?
        .ok_or(sqlx::Error::RowNotFound)?)
}

pub fn status(refusal: &Refusal) -> Status {
    match refusal {
        Refusal::Blocked => Status::AccountBlocked,
        Refusal::TrialOver => Status::TrialOver,
        Refusal::DailyLimitReached { .. } => Status::DailyLimitReached,
        Refusal::TooManyActiveMeetings => Status::RateLimited,
        Refusal::FreeBudgetReached { .. } => Status::FreeBudgetReached,
    }
}

impl RelayState {
    /// What the app is told; the admins hear of the shared budget too.
    pub(super) fn refuse(&self, refusal: Refusal) -> RelayError {
        if matches!(refusal, Refusal::FreeBudgetReached { .. }) {
            self.alerts.raise(Alert::FreeBudgetReached);
        }
        RelayError::Refused(refusal)
    }
}
