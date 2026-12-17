//! Accounts: one per mailbox, created on the first successful sign-in, deleted on request (RGPD).

use serde::Serialize;
use sqlx::{PgConnection, PgExecutor, PgPool};
use time::OffsetDateTime;
use uuid::Uuid;

use super::address::Address;
use super::trial_history::{self, HistoryKey};
use crate::usage::access::{Access, Allowances, Rights};
use crate::usage::budget::Budget;
use crate::usage::free_week::FreeWeek;
use crate::usage::used;

#[derive(Debug)]
pub struct Account {
    pub id: Uuid,
    pub email: String,
    pub mailbox: String,
    pub trial_ends_at: OffsetDateTime,
    pub free_until: Option<OffsetDateTime>,
    pub blocked_at: Option<OffsetDateTime>,
    pub free_week_started_at: Option<OffsetDateTime>,
    pub paid_until: Option<OffsetDateTime>,
    pub lifetime_at: Option<OffsetDateTime>,
}

impl Account {
    pub fn access(&self, now: OffsetDateTime) -> Access {
        let rights = Rights {
            blocked_at: self.blocked_at,
            free_until: self.free_until,
            trial_ends_at: self.trial_ends_at,
            free_week_started_at: self.free_week_started_at,
            paid_until: self.paid_until,
            lifetime_at: self.lifetime_at,
        };
        Access::of(&rights, now)
    }

    pub async fn shown(
        self,
        conn: &mut PgConnection,
        allowances: &Allowances,
        now: OffsetDateTime,
    ) -> Result<AccountShown, sqlx::Error> {
        let access = self.access(now);
        let free_week = match access {
            Access::Free { week } => {
                let used = used::read(conn, self.id, access.span(now), now).await?;
                Some(FreeWeek::of(week.is_some(), &allowances.free, &used))
            }
            Access::Blocked | Access::Lifetime | Access::Subscriber | Access::Friend | Access::Trial { .. } => None,
        };
        Ok(AccountShown {
            plan: access.plan(),
            email: self.email,
            trial_ends_at: self.trial_ends_at,
            free_week,
        })
    }
}

/// The account as the app reads it.
#[derive(Debug, Serialize)]
pub struct AccountShown {
    pub email: String,
    #[serde(with = "time::serde::rfc3339")]
    pub trial_ends_at: OffsetDateTime,
    /// Computed (`Access::plan`), never stored.
    pub plan: &'static str,
    /// Only on the free part.
    pub free_week: Option<FreeWeek>,
}

/// A new account and its fifteen days of trial; for a mailbox that had one before, the same trial, the same block and the
/// same week of the free part: the one its oldest call not forgotten yet belongs to.
pub async fn create(conn: &mut PgConnection, key: &HistoryKey, address: &Address) -> Result<Account, sqlx::Error> {
    let past = trial_history::recall(conn, key, &address.mailbox).await?;
    let (id, trial_ends_at, blocked_at) = match past {
        Some(past) => (past.account_id, Some(past.trial_ends_at), past.blocked_at),
        None => (Uuid::new_v4(), None, None),
    };
    // Deux connexions en même temps : la seconde trouve le compte de la première.
    let id = sqlx::query_scalar!(
        "INSERT INTO accounts (id, email, mailbox, trial_ends_at, blocked_at, free_week_started_at)
         VALUES ($1, $2, $3, COALESCE($4, now() + interval '15 days'), $5,
                 (SELECT min(at) FROM usage_events
                  WHERE account_id = $1 AND budget = $6 AND at > now() - interval '7 days'))
         ON CONFLICT (mailbox) DO UPDATE SET mailbox = EXCLUDED.mailbox
         RETURNING id",
        id,
        address.email,
        address.mailbox,
        trial_ends_at,
        blocked_at,
        Budget::Free.as_str()
    )
    .fetch_one(&mut *conn)
    .await?;
    find(conn, id).await?.ok_or(sqlx::Error::RowNotFound)
}

pub async fn find_by_mailbox(executor: impl PgExecutor<'_>, mailbox: &str) -> Result<Option<Account>, sqlx::Error> {
    sqlx::query_as!(
        Account,
        r#"SELECT a.id, a.email, a.mailbox, a.trial_ends_at, a.free_until, a.blocked_at, a.free_week_started_at,
                  c.paid_until AS "paid_until?", c.lifetime_at AS "lifetime_at?"
           FROM accounts a LEFT JOIN customers c ON c.account_id = a.id WHERE a.mailbox = $1"#,
        mailbox
    )
    .fetch_optional(executor)
    .await
}

pub async fn find(executor: impl PgExecutor<'_>, id: Uuid) -> Result<Option<Account>, sqlx::Error> {
    sqlx::query_as!(
        Account,
        r#"SELECT a.id, a.email, a.mailbox, a.trial_ends_at, a.free_until, a.blocked_at, a.free_week_started_at,
                  c.paid_until AS "paid_until?", c.lifetime_at AS "lifetime_at?"
           FROM accounts a LEFT JOIN customers c ON c.account_id = a.id WHERE a.id = $1"#,
        id
    )
    .fetch_optional(executor)
    .await
}

/// The account, locked until the end of the transaction: two quota decisions for one account never overlap.
pub async fn find_for_update(conn: &mut PgConnection, id: Uuid) -> Result<Option<Account>, sqlx::Error> {
    sqlx::query_as!(
        Account,
        r#"SELECT a.id, a.email, a.mailbox, a.trial_ends_at, a.free_until, a.blocked_at, a.free_week_started_at,
                  c.paid_until AS "paid_until?", c.lifetime_at AS "lifetime_at?"
           FROM accounts a LEFT JOIN customers c ON c.account_id = a.id WHERE a.id = $1 FOR UPDATE OF a"#,
        id
    )
    .fetch_optional(conn)
    .await
}

/// Everything that says who the person is goes at once: sessions and support actions with the account
/// (`ON DELETE CASCADE`), pending links, and the id on its past calls. Two things stay: a keyed hash with the end of the
/// trial (`trial_history`), and the id on the calls of the last seven days
/// (`usage::record::forget_deleted_accounts`).
pub async fn delete(pool: &PgPool, key: &HistoryKey, id: Uuid) -> Result<(), sqlx::Error> {
    let mut tx = pool.begin().await?;
    let Some(account) = find_for_update(&mut tx, id).await? else {
        return Ok(());
    };
    trial_history::remember(&mut tx, key, &account).await?;
    sqlx::query!("DELETE FROM accounts WHERE id = $1", id)
        .execute(&mut *tx)
        .await?;
    sqlx::query!("DELETE FROM login_tokens WHERE mailbox = $1", account.mailbox)
        .execute(&mut *tx)
        .await?;
    sqlx::query!(
        "UPDATE usage_events SET account_id = NULL
         WHERE account_id = $1 AND at < now() - interval '7 days'",
        id
    )
    .execute(&mut *tx)
    .await?;
    tx.commit().await
}
