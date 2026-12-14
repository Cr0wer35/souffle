//! The trial and the daily allowances, decided from the account's plan and today's usage. Pure: no I/O, `now`
//! is given, so every rule is tested without a clock or a database.

use serde::Serialize;
use time::OffsetDateTime;

use super::record::Stream;

/// Daily allowances, from the configuration (`SOUFFLE_DAILY_*`): changing them needs a restart of the API, no new
/// app version.
#[derive(Debug, Clone)]
pub struct Limits {
    pub dictation_seconds: u32,
    /// Per meeting stream: the microphone and the system audio each get this much.
    pub meeting_seconds: u32,
    /// Text relayed to Anthropic, at the provider's price.
    pub text_microdollars: u64,
    pub transcription_tokens: u32,
    pub active_meeting_tokens: u32,
}

/// What the plan allows, read from `accounts.plan` and `trial_ends_at`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Access {
    /// `friend`, set by hand: no limit at all.
    Unlimited,
    /// `trial`: the daily allowances until the end of the trial.
    TrialUntil(OffsetDateTime),
    /// `paid`, and any plan this build does not know yet: the daily allowances.
    Daily,
    /// `expired`: nothing is relayed.
    Over,
}

impl Access {
    pub fn of(plan: &str, trial_ends_at: OffsetDateTime) -> Self {
        match plan {
            "friend" => Self::Unlimited,
            "trial" => Self::TrialUntil(trial_ends_at),
            "expired" => Self::Over,
            _ => Self::Daily,
        }
    }

    /// `Ok(true)` when the daily allowances apply, `Ok(false)` for an unlimited plan.
    fn limited(self, now: OffsetDateTime) -> Result<bool, Refusal> {
        match self {
            Self::Unlimited => Ok(false),
            Self::TrialUntil(end) if now >= end => Err(Refusal::TrialOver),
            Self::Over => Err(Refusal::TrialOver),
            Self::TrialUntil(_) | Self::Daily => Ok(true),
        }
    }
}

/// Today's counted usage (rows with status `ok` only), in the Europe/Paris day.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Today {
    pub dictation_seconds: u32,
    pub meeting_mic_seconds: u32,
    pub meeting_system_seconds: u32,
    pub text_microdollars: u64,
    pub transcription_tokens: u32,
    /// Meeting tokens not reported yet whose socket may still be open (not tied to the day).
    pub active_meeting_tokens: u32,
    /// Next midnight in Europe/Paris.
    pub resets_at: OffsetDateTime,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Refusal {
    TrialOver,
    DailyLimitReached { resets_at: OffsetDateTime },
    TooManyActiveMeetings,
}

/// How many seconds the next socket of this stream may last: at most `socket_cap`, never above what is left today.
pub fn transcription_seconds(
    access: Access,
    today: &Today,
    limits: &Limits,
    stream: Stream,
    socket_cap: u32,
    now: OffsetDateTime,
) -> Result<u32, Refusal> {
    if !access.limited(now)? {
        return Ok(socket_cap);
    }
    let spent = || Refusal::DailyLimitReached {
        resets_at: today.resets_at,
    };
    if today.transcription_tokens >= limits.transcription_tokens {
        return Err(spent());
    }
    let (used, allowance) = match stream {
        Stream::Dictation => (today.dictation_seconds, limits.dictation_seconds),
        Stream::MeetingMic => (today.meeting_mic_seconds, limits.meeting_seconds),
        Stream::MeetingSystem => (today.meeting_system_seconds, limits.meeting_seconds),
    };
    if stream != Stream::Dictation && today.active_meeting_tokens >= limits.active_meeting_tokens {
        return Err(Refusal::TooManyActiveMeetings);
    }
    match allowance.saturating_sub(used) {
        0 => Err(spent()),
        left => Ok(left.min(socket_cap)),
    }
}

/// Checked before each call, not reserved: calls running at the same time all pass while the day's cost is under
/// the budget, so the overshoot is their number times the cost of one call.
pub fn messages(access: Access, today: &Today, limits: &Limits, now: OffsetDateTime) -> Result<(), Refusal> {
    if access.limited(now)? && today.text_microdollars >= limits.text_microdollars {
        return Err(Refusal::DailyLimitReached {
            resets_at: today.resets_at,
        });
    }
    Ok(())
}

struct Price {
    model: &'static str,
    input_cents: u64,
    output_cents: u64,
    /// A token read from the cache costs this many times less than a fresh one.
    cache_read_divisor: u64,
}

/// Cents per million tokens (Anthropic's prices, read 2026-12-12).
const PRICES: [Price; 2] = [
    Price {
        model: "claude-haiku-5-5",
        input_cents: 10,
        output_cents: 50,
        cache_read_divisor: 10,
    },
    Price {
        model: "claude-opus-5-5",
        input_cents: 400,
        output_cents: 2000,
        cache_read_divisor: 20,
    },
];
/// 1 cent per million tokens is 0.01 micro-dollar per token.
const CENTS_PER_MICRODOLLAR_TOKEN: u64 = 100;

/// An unknown model is priced as Opus.
fn price(model: &str) -> &'static Price {
    PRICES.iter().find(|price| price.model == model).unwrap_or(&PRICES[1])
}

/// Input tokens as if none had gone through the cache, at the same cost: a token kept for five minutes costs a quarter
/// more, one read back far less. Rounded up.
pub fn input_equivalent(model: &str, fresh: u64, cache_written: u64, cache_read: u64) -> u64 {
    let written = cache_written.saturating_mul(5).div_ceil(4);
    let read = cache_read.div_ceil(price(model).cache_read_divisor);
    fresh.saturating_add(written).saturating_add(read)
}

/// Provider price of a call in micro-dollars: Opus costs forty times Haiku.
pub fn cost_microdollars(model: &str, input_tokens: u64, output_tokens: u64) -> u64 {
    let price = price(model);
    let cents = input_tokens
        .saturating_mul(price.input_cents)
        .saturating_add(output_tokens.saturating_mul(price.output_cents));
    cents.div_ceil(CENTS_PER_MICRODOLLAR_TOKEN)
}

/// ElevenLabs realtime transcription: 0.22 $ per hour, billed per second.
const AUDIO_MICRODOLLARS_PER_HOUR: u64 = 220_000;

/// Provider price of transcribed seconds in micro-dollars, rounded up.
pub fn audio_cost_microdollars(seconds: u64) -> u64 {
    seconds.saturating_mul(AUDIO_MICRODOLLARS_PER_HOUR).div_ceil(3600)
}

/// What `GET /v1/me` shows next to the account.
#[derive(Debug, Serialize)]
pub struct Summary {
    pub trial_days_left: Option<i64>,
    pub today: UsageToday,
    /// `None` for an unlimited plan.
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

pub fn summary(access: Access, today: &Today, limits: &Limits, now: OffsetDateTime) -> Summary {
    let trial_days_left = match access {
        // Un jour entamé compte : 14 jours et 1 heure, c'est 15 jours.
        Access::TrialUntil(end) => Some(((end - now).whole_seconds().max(0) + 86_399) / 86_400),
        Access::Unlimited | Access::Daily | Access::Over => None,
    };
    let limits = (access != Access::Unlimited).then_some(LimitsShown {
        dictation_seconds: limits.dictation_seconds,
        meeting_seconds: limits.meeting_seconds,
        text_microdollars: limits.text_microdollars,
    });
    let today = UsageToday {
        dictation_seconds: today.dictation_seconds,
        meeting_seconds: today.meeting_mic_seconds.max(today.meeting_system_seconds),
        text_microdollars: today.text_microdollars,
        resets_at: today.resets_at,
    };
    Summary {
        trial_days_left,
        today,
        limits,
    }
}
