//! The allowances, without clock nor database.

use time::OffsetDateTime;
use time::macros::datetime;

use crate::usage::access::{Allowances, FREE, FRIEND, SUBSCRIBER};
use crate::usage::quota::{self, Limits, Refusal, StreamUse, Used};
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
        subscriber: SUBSCRIBER,
        free: FREE,
        trials_daily_microdollars: 10_000_000,
        testers_daily_microdollars: 10_000_000,
        free_daily_microdollars: 10_000_000,
    }
}

pub fn nothing_used() -> Used {
    Used {
        dictation: StreamUse::default(),
        meeting_mic: StreamUse::default(),
        meeting_system: StreamUse::default(),
        text_microdollars: 0,
        active_meeting_tokens: 0,
        by_the_week: false,
        resets_at: RESETS_AT,
    }
}

fn used(seconds: u32, tokens: u32) -> StreamUse {
    StreamUse { seconds, tokens }
}

fn dictation(today: &Used) -> Result<u32, Refusal> {
    quota::transcription_seconds(&limits(), today, Stream::Dictation, 600)
}

fn meeting(today: &Used, stream: Stream) -> Result<u32, Refusal> {
    quota::transcription_seconds(&limits(), today, stream, HALF_AN_HOUR)
}

#[test]
fn a_meeting_gets_what_is_left_and_a_dictation_ends_normally() {
    let today = Used {
        dictation: used(3599, 10),
        meeting_mic: used(3 * 3600 - 300, 6),
        ..nothing_used()
    };

    assert_eq!(meeting(&today, Stream::MeetingMic), Ok(300));
    assert_eq!(meeting(&nothing_used(), Stream::MeetingMic), Ok(HALF_AN_HOUR));
    assert_eq!(dictation(&today), Ok(600), "one second left is enough to speak");
}

#[test]
fn an_exhausted_stream_is_refused_until_midnight_in_paris() {
    let today = Used {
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
    let today = |tokens| Used {
        dictation: used(0, tokens),
        meeting_mic: used(0, 10),
        ..nothing_used()
    };

    assert!(dictation(&today(289)).is_ok());
    assert_eq!(dictation(&today(290)), Err(SPENT));
}

#[test]
fn a_meeting_stream_that_reports_no_second_still_runs_out_of_tokens() {
    let today = Used {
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
    let today = Used {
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
    let spent = |text_microdollars| Used {
        text_microdollars,
        ..nothing_used()
    };

    assert_eq!(quota::messages(&limits(), &spent(499_999)), Ok(()));
    assert_eq!(quota::messages(&limits(), &spent(500_000)), Err(SPENT));
}

#[test]
fn a_week_used_up_says_the_day_it_comes_back() {
    let week = Used {
        dictation: used(480, 60),
        text_microdollars: 150_000,
        by_the_week: true,
        ..nothing_used()
    };
    let spent = Refusal::WeeklyLimitReached { resets_at: RESETS_AT };

    assert_eq!(
        quota::transcription_seconds(&FREE, &week, Stream::Dictation, 600),
        Err(spent.clone())
    );
    assert_eq!(quota::messages(&FREE, &week), Err(spent));
    assert_eq!(
        quota::transcription_seconds(&FREE, &week, Stream::MeetingMic, HALF_AN_HOUR),
        Ok(HALF_AN_HOUR)
    );
}
