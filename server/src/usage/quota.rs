//! The daily allowances of one account, decided from today's usage. Pure: no I/O.

use time::OffsetDateTime;

use super::budget::Budget;
use super::record::Stream;

/// Daily limits of one kind of access (`usage::access`).
#[derive(Debug, Clone)]
pub struct Limits {
    pub dictation_seconds: u32,
    /// Per meeting stream: the microphone and the system audio each get this much.
    pub meeting_seconds: u32,
    /// Text relayed to Anthropic, at the provider's price.
    pub text_microdollars: u64,
    /// Dictation and meetings together.
    pub transcription_tokens: u32,
    /// Per meeting stream. The app says how long a socket lasted, and may lie: the number of sockets cannot.
    pub meeting_tokens: u32,
    pub active_meeting_tokens: u32,
}

/// What one transcription stream used today.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct StreamUse {
    pub seconds: u32,
    pub tokens: u32,
}

/// Today's usage of one account, in the Europe/Paris day.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Today {
    pub dictation: StreamUse,
    pub meeting_mic: StreamUse,
    pub meeting_system: StreamUse,
    pub text_microdollars: u64,
    /// Meeting tokens not reported yet whose socket may still be open (not tied to the day).
    pub active_meeting_tokens: u32,
    /// Next midnight in Europe/Paris.
    pub resets_at: OffsetDateTime,
}

impl Today {
    fn transcription_tokens(&self) -> u32 {
        self.dictation.tokens + self.meeting_mic.tokens + self.meeting_system.tokens
    }

    fn spent(&self) -> Refusal {
        Refusal::DailyLimitReached {
            resets_at: self.resets_at,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Refusal {
    Blocked,
    TrialOver,
    DailyLimitReached {
        resets_at: OffsetDateTime,
    },
    TooManyActiveMeetings,
    /// The rest of the shared budget is held by calls that are about to end: worth another try.
    BudgetHeld,
    /// Not this account's doing: all those that share its budget have used the day's (`usage::budget`).
    FreeBudgetReached {
        budget: Budget,
        resets_at: OffsetDateTime,
    },
}

/// How many seconds the next socket of this stream may last: at most `socket_cap`, never above what is left today.
pub fn transcription_seconds(limits: &Limits, today: &Today, stream: Stream, socket_cap: u32) -> Result<u32, Refusal> {
    if today.transcription_tokens() >= limits.transcription_tokens {
        return Err(today.spent());
    }
    let (used, allowance) = match stream {
        Stream::Dictation => (today.dictation, limits.dictation_seconds),
        Stream::MeetingMic => (today.meeting_mic, limits.meeting_seconds),
        Stream::MeetingSystem => (today.meeting_system, limits.meeting_seconds),
    };
    if stream.is_meeting() {
        if used.tokens >= limits.meeting_tokens {
            return Err(today.spent());
        }
        if today.active_meeting_tokens >= limits.active_meeting_tokens {
            return Err(Refusal::TooManyActiveMeetings);
        }
    }
    match allowance.saturating_sub(used.seconds) {
        0 => Err(today.spent()),
        left => Ok(left.min(socket_cap)),
    }
}

/// Checked before each call, not reserved: calls running at the same time all pass while the day's cost is under
/// the limit, so the overshoot is their number (`relay::in_flight`) times the cost of one call.
pub fn messages(limits: &Limits, today: &Today) -> Result<(), Refusal> {
    if today.text_microdollars >= limits.text_microdollars {
        return Err(today.spent());
    }
    Ok(())
}
