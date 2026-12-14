//! The daily allowances, without clock nor database.

use time::OffsetDateTime;
use time::macros::datetime;

use crate::usage::access::{Allowances, FRIEND};
use crate::usage::quota::{self, Limits, Refusal, StreamUse, Today};
use crate::usage::record::Stream;

const RESETS_AT: OffsetDateTime = datetime!(2026-12-12 23:00 UTC);
const SPENT: Refusal = Refusal::DailyLimitReached { resets_at: RESETS_AT };
const HALF_AN_HOUR: u32 = 1800;

fn limits() -> Limits {
    Limits {
        dictation_seconds: 3600,
        meeting_seconds: 3 * 3600,
        text_microdollars: 500_000,
        transcription_tokens: 300,
        meeting_tokens: 30,
        active_meeting_tokens: 3,
    }
}

pub fn allowances() -> Allowances {
    Allowances {
        trial: limits(),
        friend: FRIEND,
        trials_daily_microdollars: 10_000_000,
        testers_daily_microdollars: 10_000_000,
    }
}

pub fn nothing_used() -> Today {
    Today {
        dictation: StreamUse::default(),
        meeting_mic: StreamUse::default(),
        meeting_system: StreamUse::default(),
        text_microdollars: 0,
        active_meeting_tokens: 0,
        resets_at: RESETS_AT,
    }
}

fn used(seconds: u32, tokens: u32) -> StreamUse {
    StreamUse { seconds, tokens }
}

fn dictation(today: &Today) -> Result<u32, Refusal> {
    quota::transcription_seconds(&limits(), today, Stream::Dictation, 600)
}

fn meeting(today: &Today, stream: Stream) -> Result<u32, Refusal> {
    quota::transcription_seconds(&limits(), today, stream, HALF_AN_HOUR)
}

#[test]
fn a_token_never_allows_more_than_what_is_left_today() {
    let today = Today {
        dictation: used(3300, 10),
        ..nothing_used()
    };

    assert_eq!(dictation(&today), Ok(300));
    assert_eq!(dictation(&nothing_used()), Ok(600));
}

#[test]
fn an_exhausted_stream_is_refused_until_midnight_in_paris() {
    let today = Today {
        dictation: used(3600, 10),
        meeting_mic: used(3 * 3600, 6),
        ..nothing_used()
    };

    assert_eq!(dictation(&today), Err(SPENT));
    assert_eq!(meeting(&today, Stream::MeetingMic), Err(SPENT));
    assert_eq!(
        meeting(&today, Stream::MeetingSystem),
        Ok(HALF_AN_HOUR),
        "each stream has its own allowance"
    );
}

#[test]
fn at_most_300_tokens_a_day() {
    let today = |tokens| Today {
        dictation: used(0, tokens),
        meeting_mic: used(0, 10),
        ..nothing_used()
    };

    assert!(dictation(&today(289)).is_ok());
    assert_eq!(dictation(&today(290)), Err(SPENT));
}

#[test]
fn a_meeting_stream_that_reports_no_second_still_runs_out_of_tokens() {
    let today = Today {
        meeting_mic: used(0, 30),
        meeting_system: used(0, 29),
        ..nothing_used()
    };

    assert_eq!(meeting(&today, Stream::MeetingMic), Err(SPENT));
    assert!(meeting(&today, Stream::MeetingSystem).is_ok());
    assert!(dictation(&today).is_ok(), "a dictation is not a meeting");
}

#[test]
fn at_most_three_active_meeting_tokens() {
    let today = Today {
        active_meeting_tokens: 3,
        ..nothing_used()
    };

    assert_eq!(
        meeting(&today, Stream::MeetingSystem),
        Err(Refusal::TooManyActiveMeetings)
    );
    assert!(dictation(&today).is_ok(), "a dictation is not a meeting");
}

#[test]
fn text_stops_once_the_day_s_budget_is_spent() {
    let spent = |text_microdollars| Today {
        text_microdollars,
        ..nothing_used()
    };

    assert_eq!(quota::messages(&limits(), &spent(499_999)), Ok(()));
    assert_eq!(quota::messages(&limits(), &spent(500_000)), Err(SPENT));
}
