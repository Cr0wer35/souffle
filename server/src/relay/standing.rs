//! Whether one account may make one more call: its access, its day, then the budget it shares (`usage::budget`). Read
//! before any provider call.

use sqlx::PgConnection;
use time::OffsetDateTime;
use uuid::Uuid;

use super::RelayState;
use super::error::RelayError;
use crate::alert::Alert;
use crate::auth::account::{self, Account};
use crate::usage::access::{Access, Allowances};
use crate::usage::budget::{self, Budget, Spent};
use crate::usage::quota::{Limits, Refusal, Today};
use crate::usage::record::Status;
use crate::usage::today;

pub struct Standing {
    access: Access,
    today: Today,
    /// `None` for an account that may spend nothing.
    shared: Option<(Budget, Spent)>,
}

impl Standing {
    /// In the transaction that writes what the call takes: the next decision waits for it.
    pub async fn read(conn: &mut PgConnection, account: &Account, now: OffsetDateTime) -> Result<Self, sqlx::Error> {
        budget::one_decision_at_a_time(conn).await?;
        let access = account.access(now);
        let shared = match access.budget() {
            Some(budget) => Some((budget, budget::spent_today(conn, budget, now).await?)),
            None => None,
        };
        Ok(Self {
            access,
            today: today::read(conn, account.id, now).await?,
            shared,
        })
    }

    pub fn budget(&self) -> Option<Budget> {
        self.shared.map(|(budget, _)| budget)
    }

    /// `decide` applies the account's own limits, `takes` says what the call it allows can cost at most. The shared budget
    /// comes last: an account that has used its day is told so, not that Souffle is full.
    pub fn decide<T>(
        &self,
        allowances: &Allowances,
        decide: impl FnOnce(&Limits, &Today) -> Result<T, Refusal>,
        takes: impl FnOnce(&T) -> u64,
    ) -> Result<T, Refusal> {
        let allowed = decide(self.access.limits(allowances)?, &self.today)?;
        let Some((budget, spent)) = self.shared else {
            return Ok(allowed);
        };
        let cap = allowances.daily_microdollars(budget);
        let after = spent.for_good.saturating_add(takes(&allowed));
        if after > cap {
            return Err(Refusal::FreeBudgetReached {
                budget,
                resets_at: self.today.resets_at,
            });
        }
        if after.saturating_add(spent.held) > cap {
            return Err(Refusal::BudgetHeld);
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
        Refusal::TooManyActiveMeetings | Refusal::BudgetHeld => Status::RateLimited,
        Refusal::FreeBudgetReached { .. } => Status::FreeBudgetReached,
    }
}

impl RelayState {
    /// What the app is told; the admins hear of the shared budget too.
    pub(super) fn refuse(&self, refusal: Refusal) -> RelayError {
        if let Refusal::FreeBudgetReached { budget, .. } = refusal {
            self.alerts.raise(Alert::BudgetReached(budget));
        }
        RelayError::Refused(refusal)
    }
}
