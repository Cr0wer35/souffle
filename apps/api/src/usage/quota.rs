//! The allowances of one account, decided from what it used over the same days. Pure: no I/O.

use time::OffsetDateTime;

use super::budget::Budget;
use super::record::Stream;

/// The limits of one kind of access (`usage::access`), over a day or a week.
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

/// What one transcription stream used.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct StreamUse {
    pub seconds: u32,
    pub tokens: u32,
}

/// The days an allowance covers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Span {
    /// The Europe/Paris calendar day.
    Day,
    Week {
        starts_at: OffsetDateTime,
        resets_at: OffsetDateTime,
    },
}

/// What one account used over its span.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Used {
    pub dictation: StreamUse,
    pub meeting_mic: StreamUse,
    pub meeting_system: StreamUse,
    pub text_microdollars: u64,
    /// Meeting tokens not reported yet whose socket may still be open (not tied to the span).
    pub active_meeting_tokens: u32,
    pub by_the_week: bool,
    /// Next midnight in Europe/Paris, or the end of the week.
    pub resets_at: OffsetDateTime,
}

impl Used {
    fn transcription_tokens(&self) -> u32 {
        self.dictation.tokens + self.meeting_mic.tokens + self.meeting_system.tokens
    }

    fn spent(&self) -> Refusal {
        let resets_at = self.resets_at;
        if self.by_the_week {
            Refusal::WeeklyLimitReached { resets_at }
        } else {
            Refusal::DailyLimitReached { resets_at }
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Refusal {
    Blocked,
    DailyLimitReached {
        resets_at: OffsetDateTime,
    },
    WeeklyLimitReached {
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

/// How many seconds the next socket of this stream may last. A meeting gets what is left, at most `socket_cap`: it goes on
/// over the next one. A dictation gets `socket_cap` whatever is left: started under the limit, it ends normally.
pub fn transcription_seconds(limits: &Limits, used: &Used, stream: Stream, socket_cap: u32) -> Result<u32, Refusal> {
    if used.transcription_tokens() >= limits.transcription_tokens {
        return Err(used.spent());
    }
    let (stream_use, allowance) = match stream {
        Stream::Dictation => (used.dictation, limits.dictation_seconds),
        Stream::MeetingMic => (used.meeting_mic, limits.meeting_seconds),
        Stream::MeetingSystem => (used.meeting_system, limits.meeting_seconds),
    };
    if stream.is_meeting() {
        if stream_use.tokens >= limits.meeting_tokens {
            return Err(used.spent());
        }
        if used.active_meeting_tokens >= limits.active_meeting_tokens {
            return Err(Refusal::TooManyActiveMeetings);
        }
    }
    match allowance.saturating_sub(stream_use.seconds) {
        0 => Err(used.spent()),
        _ if stream == Stream::Dictation => Ok(socket_cap),
        left => Ok(left.min(socket_cap)),
    }
}

/// Checked before each call, not reserved: calls running at the same time all pass while what was spent is under
/// the limit, so the overshoot is their number (`relay::in_flight`) times the cost of one call.
pub fn messages(limits: &Limits, used: &Used) -> Result<(), Refusal> {
    if used.text_microdollars >= limits.text_microdollars {
        return Err(used.spent());
    }
    Ok(())
}
