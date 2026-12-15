//! What is left of the free part this week, as the app shows it.

use serde::Serialize;
use time::OffsetDateTime;

use super::quota::{Limits, Used};

/// The server never sees a dictated text: it counts seconds of speech, at a fair pace for dictated French.
const WORDS_PER_MINUTE: u32 = 125;

/// About how many words are dictated in this time.
pub fn words(seconds: u32) -> u32 {
    seconds * WORDS_PER_MINUTE / 60
}

#[derive(Debug, PartialEq, Eq, Serialize)]
pub struct FreeWeek {
    /// About: to the ten below.
    pub words_left: u32,
    /// Of the meeting stream that used the most.
    pub meeting_seconds_left: u32,
    /// `None` before the first use: the week has not begun.
    #[serde(with = "time::serde::rfc3339::option")]
    pub resets_at: Option<OffsetDateTime>,
}

impl FreeWeek {
    pub fn of(has_begun: bool, limits: &Limits, used: &Used) -> Self {
        let meeting = used.meeting_mic.seconds.max(used.meeting_system.seconds);
        let words = words(limits.dictation_seconds.saturating_sub(used.dictation.seconds));
        Self {
            words_left: words / 10 * 10,
            meeting_seconds_left: limits.meeting_seconds.saturating_sub(meeting),
            resets_at: has_begun.then_some(used.resets_at),
        }
    }
}
