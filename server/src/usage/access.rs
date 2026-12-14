//! What an account may use right now. The only place that decides, from dates alone: nothing stores the result, so
//! nothing can contradict it. Pure, `now` is given.

use time::{Duration, OffsetDateTime};

use super::budget::Budget;
use super::quota::{Limits, Refusal, Span};

/// What the database knows of an account's rights.
#[derive(Debug, Clone, Copy)]
pub struct Rights {
    pub blocked_at: Option<OffsetDateTime>,
    pub free_until: Option<OffsetDateTime>,
    pub trial_ends_at: OffsetDateTime,
    /// When the last week of the free part began, over or not.
    pub free_week_started_at: Option<OffsetDateTime>,
    /// What Stripe said last (`billing::sync`).
    pub paid_until: Option<OffsetDateTime>,
    pub lifetime_at: Option<OffsetDateTime>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Access {
    /// By us, with a reason (`deploy/support.sh block`).
    Blocked,
    /// The launch offer, paid once.
    Lifetime,
    Subscriber,
    /// A friend or a tester, until a date: wide limits, never unlimited.
    Friend,
    Trial {
        ends_at: OffsetDateTime,
    },
    /// After the trial: a little every week, for as long as they like.
    Free {
        /// The running week began then. `None`: it begins with the next call.
        week: Option<OffsetDateTime>,
    },
}

impl Access {
    /// The first rule that applies wins; whoever none of them knows has the free part.
    pub fn of(rights: &Rights, now: OffsetDateTime) -> Self {
        if rights.blocked_at.is_some() {
            return Self::Blocked;
        }
        // Avant l'ami : qui paie ne dépend d'aucun budget partagé.
        if rights.lifetime_at.is_some() {
            return Self::Lifetime;
        }
        if rights.paid_until.is_some_and(|until| now < until) {
            return Self::Subscriber;
        }
        if rights.free_until.is_some_and(|until| now < until) {
            return Self::Friend;
        }
        if now < rights.trial_ends_at {
            return Self::Trial {
                ends_at: rights.trial_ends_at,
            };
        }
        Self::Free {
            week: rights.free_week_started_at.filter(|start| now < *start + FREE_WEEK),
        }
    }

    /// The `plan` of `GET /v1/me`. An app that does not know a name shows nothing about it.
    pub fn plan(self) -> &'static str {
        match self {
            Self::Blocked => "blocked",
            Self::Lifetime => "lifetime",
            Self::Subscriber => "subscriber",
            Self::Friend => "friend",
            Self::Trial { .. } => "trial",
            Self::Free { .. } => "free",
        }
    }

    /// Over what its use is counted.
    pub fn span(self, now: OffsetDateTime) -> Span {
        match self {
            Self::Free { week } => {
                let starts_at = week.unwrap_or(now);
                Span::Week {
                    starts_at,
                    resets_at: starts_at + FREE_WEEK,
                }
            }
            Self::Blocked | Self::Lifetime | Self::Subscriber | Self::Friend | Self::Trial { .. } => Span::Day,
        }
    }

    /// The budget its calls share with the others who do not pay. `None` for who pays, and for who may spend nothing.
    pub fn budget(self) -> Option<Budget> {
        match self {
            Self::Trial { .. } => Some(Budget::Trials),
            Self::Friend => Some(Budget::Testers),
            Self::Free { .. } => Some(Budget::Free),
            Self::Lifetime | Self::Subscriber | Self::Blocked => None,
        }
    }

    /// The limits of this kind of access over its `span`, or why there are none.
    pub fn limits(self, allowances: &Allowances) -> Result<&Limits, Refusal> {
        match self {
            Self::Blocked => Err(Refusal::Blocked),
            Self::Lifetime | Self::Subscriber => Ok(&allowances.subscriber),
            Self::Friend => Ok(&allowances.friend),
            Self::Trial { .. } => Ok(&allowances.trial),
            Self::Free { .. } => Ok(&allowances.free),
        }
    }
}

/// Wide enough for a day of work, never endless: a stolen session costs no more than this.
pub const FRIEND: Limits = Limits {
    dictation_seconds: 4 * 3600,
    meeting_seconds: 8 * 3600,
    text_microdollars: 3_000_000,
    transcription_tokens: 600,
    meeting_tokens: 48,
    active_meeting_tokens: 6,
};

/// Who pays, by the month or once: far above a day of work, and the most a stolen session can cost.
pub const SUBSCRIBER: Limits = FRIEND;

/// The seven days that follow the first use, so that nobody waits for a Monday.
const FREE_WEEK: Duration = Duration::days(7);

/// The free part, a week: about 1,000 words (`free_week::WORDS_PER_MINUTE`), half an hour of meeting, and texts for far
/// more than both need, since live correction asks for one at every pause.
pub const FREE: Limits = Limits {
    dictation_seconds: 8 * 60,
    meeting_seconds: 30 * 60,
    text_microdollars: 150_000,
    transcription_tokens: 400,
    meeting_tokens: 15,
    active_meeting_tokens: 3,
};

/// The limits of each kind of access, and what all its accounts may cost together in a day.
#[derive(Debug, Clone)]
pub struct Allowances {
    pub trial: Limits,
    pub friend: Limits,
    pub subscriber: Limits,
    pub free: Limits,
    pub trials_daily_microdollars: u64,
    pub testers_daily_microdollars: u64,
    pub free_daily_microdollars: u64,
}

impl Allowances {
    pub fn daily_microdollars(&self, budget: Budget) -> u64 {
        match budget {
            Budget::Trials => self.trials_daily_microdollars,
            Budget::Testers => self.testers_daily_microdollars,
            Budget::Free => self.free_daily_microdollars,
        }
    }
}
