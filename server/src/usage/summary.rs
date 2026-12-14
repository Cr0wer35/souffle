//! What `GET /v1/me` shows next to the account.

use serde::Serialize;
use time::OffsetDateTime;

use super::access::{Access, Allowances};
use super::quota::Today;

#[derive(Debug, Serialize)]
pub struct Summary {
    /// `None` when the account is neither in its trial nor past it.
    pub trial_days_left: Option<i64>,
    pub today: UsageToday,
    /// `None` when nothing is allowed.
    pub limits: Option<LimitsShown>,
}

#[derive(Debug, Serialize)]
pub struct UsageToday {
    pub dictation_seconds: u32,
    /// The longer of the two meeting streams.
    pub meeting_seconds: u32,
    pub text_microdollars: u64,
    #[serde(with = "time::serde::rfc3339")]
    pub resets_at: OffsetDateTime,
}

#[derive(Debug, Serialize)]
pub struct LimitsShown {
    pub dictation_seconds: u32,
    pub meeting_seconds: u32,
    pub text_microdollars: u64,
}

impl Summary {
    pub fn of(access: Access, today: &Today, allowances: &Allowances, now: OffsetDateTime) -> Self {
        let trial_days_left = match access {
            // Un jour entamé compte : 14 jours et 1 heure, c'est 15 jours.
            Access::Trial { ends_at } => Some(((ends_at - now).whole_seconds().max(0) + 86_399) / 86_400),
            Access::Over => Some(0),
            Access::Friend | Access::Blocked => None,
        };
        let limits = access.limits(allowances).ok().map(|limits| LimitsShown {
            dictation_seconds: limits.dictation_seconds,
            meeting_seconds: limits.meeting_seconds,
            text_microdollars: limits.text_microdollars,
        });
        let today = UsageToday {
            dictation_seconds: today.dictation.seconds,
            meeting_seconds: today.meeting_mic.seconds.max(today.meeting_system.seconds),
            text_microdollars: today.text_microdollars,
            resets_at: today.resets_at,
        };
        Self {
            trial_days_left,
            today,
            limits,
        }
    }
}
