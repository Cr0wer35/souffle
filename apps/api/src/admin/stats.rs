//! Read-only aggregates over `accounts`, `usage_events` and `customers`, per Europe/Paris day. Numbers only: no e-mail, no
//! account id leaves this module (nor `newcomers`).

use std::collections::BTreeMap;

use serde::Serialize;
use sqlx::PgPool;
use time::Date;
use time::OffsetDateTime;
use time::format_description::BorrowedFormatItem;
use time::macros::format_description;

use super::AdminState;
use super::income::{self, CostByAccess, Paying};
use super::newcomers::{self, Activation};
use crate::billing::reason;
use crate::usage::budget::{self, Budget};
use crate::windows;

const DAY_FORMAT: &[BorrowedFormatItem<'_>] = format_description!("[year]-[month]-[day]");
/// About a year: the days are listed one by one.
const MAX_DAYS: i64 = 366;

/// Europe/Paris days, both included.
pub struct Period {
    pub(super) from: Date,
    pub(super) to: Date,
}

impl Period {
    pub fn parse(from: &str, to: &str) -> Result<Self, String> {
        let day = |raw: &str| Date::parse(raw, DAY_FORMAT).map_err(|_| format!("{raw} is not a YYYY-MM-DD day"));
        let period = Self {
            from: day(from)?,
            to: day(to)?,
        };
        let days = (period.to - period.from).whole_days();
        if days < 0 {
            return Err("to is before from".to_owned());
        }
        if days >= MAX_DAYS {
            return Err(format!("at most {MAX_DAYS} days"));
        }
        Ok(period)
    }
}

#[derive(Debug, Serialize)]
pub struct Stats {
    pub from: String,
    pub to: String,
    pub accounts_created: i64,
    /// Every account starts with a trial: the accounts created.
    pub trials_started: i64,
    /// Trials whose end fell in the period, already past.
    pub trials_ended: i64,
    /// Accounts with at least one relayed call in the period, each counted once.
    pub active_accounts: i64,
    /// Of the accounts created in the period whose first seven days are over.
    pub activation: Activation,
    /// Accounts created in the period, by answer to « Comment avez-vous connu Souffle ? » (`unsaid`: none).
    pub sources: BTreeMap<String, i64>,
    /// Whoever confirmed they want to hear about Windows, today, whatever the period.
    pub windows_waiting: i64,
    /// Stops and withdrawals of the period, by `stop` or `withdraw`, then by reason (`unsaid`: none given).
    pub leaving: BTreeMap<String, BTreeMap<String, i64>>,
    pub budget_today: BudgetToday,
    pub paying: Paying,
    pub cost_microdollars: u64,
    pub estimated_cost_eur: f64,
    pub cost_by_access: CostByAccess,
    /// Relay calls refused or failed, by code (sign-in errors are not stored).
    pub errors: BTreeMap<String, i64>,
    pub days: Vec<Day>,
}

/// Today, whatever the period: what the accounts that do not pay may still spend together.
#[derive(Debug, Serialize)]
pub struct BudgetToday {
    pub spent_microdollars: u64,
    pub limit_microdollars: u64,
}

#[derive(Debug, Serialize)]
pub struct Day {
    pub day: String,
    pub accounts_created: i64,
    /// Accounts with at least one relayed call, served or not.
    pub active_accounts: i64,
    /// Reported seconds, or the seconds allowed while unreported: an upper bound.
    pub dictation_seconds: i64,
    /// Both streams added, as ElevenLabs bills them.
    pub meeting_seconds: i64,
    pub transcription_tokens: i64,
    pub input_tokens: i64,
    pub output_tokens: i64,
    /// As kept on each call: failed ones included when the provider may bill them.
    pub cost_microdollars: u64,
}

pub async fn read(state: &AdminState, period: &Period, now: OffsetDateTime) -> Result<Stats, sqlx::Error> {
    let pool = &state.pool;
    let totals = sqlx::query!(
        r#"WITH period AS (
               SELECT $1::date::timestamp AT TIME ZONE 'Europe/Paris' AS starts,
                      ($2::date + 1)::timestamp AT TIME ZONE 'Europe/Paris' AS ends
           )
           SELECT
               (SELECT COUNT(*) FROM accounts, period WHERE created_at >= starts AND created_at < ends)
                   AS "accounts_created!",
               (SELECT COUNT(*) FROM accounts, period
                WHERE trial_ends_at >= starts AND trial_ends_at < ends AND trial_ends_at <= now())
                   AS "trials_ended!",
               (SELECT COUNT(DISTINCT account_id) FROM usage_events, period WHERE at >= starts AND at < ends)
                   AS "active_accounts!""#,
        period.from,
        period.to
    )
    .fetch_one(pool)
    .await?;
    let days = days(pool, period).await?;
    let cost_microdollars = days.iter().map(|day| day.cost_microdollars).sum::<u64>();
    Ok(Stats {
        from: format_day(period.from),
        to: format_day(period.to),
        accounts_created: totals.accounts_created,
        trials_started: totals.accounts_created,
        trials_ended: totals.trials_ended,
        active_accounts: totals.active_accounts,
        activation: newcomers::activation(pool, period, now).await?,
        sources: newcomers::sources(pool, period).await?,
        windows_waiting: windows::waitlist::waiting(pool).await?,
        leaving: reason::counted(pool, period.from, period.to).await?,
        budget_today: budget_today(state, now).await?,
        paying: income::paying(pool).await?,
        cost_microdollars,
        estimated_cost_eur: euros(cost_microdollars, state.eur_per_usd),
        cost_by_access: income::cost_by_access(pool, period).await?,
        errors: errors(pool, period).await?,
        days,
    })
}

async fn budget_today(state: &AdminState, now: OffsetDateTime) -> Result<BudgetToday, sqlx::Error> {
    let mut conn = state.pool.acquire().await?;
    let mut spent_microdollars = 0;
    for budget in [Budget::Trials, Budget::Testers, Budget::Free] {
        let spent = budget::spent_today(&mut conn, budget, now).await?;
        spent_microdollars += spent.for_good + spent.held;
    }
    let limits = &state.allowances;
    Ok(BudgetToday {
        spent_microdollars,
        limit_microdollars: limits.trials_daily_microdollars
            + limits.testers_daily_microdollars
            + limits.free_daily_microdollars,
    })
}

async fn days(pool: &PgPool, period: &Period) -> Result<Vec<Day>, sqlx::Error> {
    let rows = sqlx::query!(
        r#"WITH days AS (
               SELECT d::date AS day, d AT TIME ZONE 'Europe/Paris' AS starts,
                      (d + interval '1 day') AT TIME ZONE 'Europe/Paris' AS ends
               FROM generate_series($1::date::timestamp, $2::date::timestamp, interval '1 day') AS d
           )
           SELECT days.day AS "day!",
               (SELECT COUNT(*) FROM accounts a WHERE a.created_at >= days.starts AND a.created_at < days.ends)
                   AS "accounts_created!",
               COUNT(DISTINCT u.account_id) AS "active_accounts!",
               COALESCE(SUM(COALESCE(u.seconds_reported, u.seconds_allowed))
                   FILTER (WHERE u.status = 'ok' AND u.kind = 'dictation'), 0) AS "dictation_seconds!",
               COALESCE(SUM(COALESCE(u.seconds_reported, u.seconds_allowed))
                   FILTER (WHERE u.status = 'ok' AND u.kind IN ('meeting_mic', 'meeting_system')), 0)
                   AS "meeting_seconds!",
               COUNT(u.id) FILTER (WHERE u.status = 'ok' AND u.kind <> 'messages') AS "transcription_tokens!",
               COALESCE(SUM(u.input_tokens) FILTER (WHERE u.status = 'ok' AND u.kind = 'messages'), 0)
                   AS "input_tokens!",
               COALESCE(SUM(u.output_tokens) FILTER (WHERE u.status = 'ok' AND u.kind = 'messages'), 0)
                   AS "output_tokens!",
               COALESCE(SUM(u.cost_microdollars), 0)::bigint AS "cost!"
           FROM days
           LEFT JOIN usage_events u ON u.at >= days.starts AND u.at < days.ends
           GROUP BY days.day, days.starts, days.ends
           ORDER BY days.day"#,
        period.from,
        period.to
    )
    .fetch_all(pool)
    .await?;
    Ok(rows
        .into_iter()
        .map(|row| Day {
            day: format_day(row.day),
            accounts_created: row.accounts_created,
            active_accounts: row.active_accounts,
            dictation_seconds: row.dictation_seconds,
            meeting_seconds: row.meeting_seconds,
            transcription_tokens: row.transcription_tokens,
            input_tokens: row.input_tokens,
            output_tokens: row.output_tokens,
            cost_microdollars: u64::try_from(row.cost).unwrap_or(0),
        })
        .collect())
}

async fn errors(pool: &PgPool, period: &Period) -> Result<BTreeMap<String, i64>, sqlx::Error> {
    let rows = sqlx::query!(
        r#"SELECT status AS "status!", COUNT(*) AS "count!"
           FROM usage_events
           WHERE status NOT IN ('ok', 'running')
               AND at >= $1::date::timestamp AT TIME ZONE 'Europe/Paris'
               AND at < ($2::date + 1)::timestamp AT TIME ZONE 'Europe/Paris'
           GROUP BY status"#,
        period.from,
        period.to
    )
    .fetch_all(pool)
    .await?;
    Ok(rows.into_iter().map(|row| (row.status, row.count)).collect())
}

/// Rounded to the cent.
pub(super) fn euros(microdollars: u64, eur_per_usd: f64) -> f64 {
    (microdollars as f64 / 1_000_000.0 * eur_per_usd * 100.0).round() / 100.0
}

pub(super) fn format_day(day: Date) -> String {
    day.format(DAY_FORMAT).unwrap_or_default()
}
