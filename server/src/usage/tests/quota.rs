//! The trial and the daily allowances, without clock nor database.

use time::macros::datetime;
use time::{Duration, OffsetDateTime};

use crate::usage::quota::{self, Access, Limits, Refusal, Today};
use crate::usage::record::Stream;

const NOW: OffsetDateTime = datetime!(2026-12-12 10:00 UTC);
const RESETS_AT: OffsetDateTime = datetime!(2026-12-12 23:00 UTC);

fn limits() -> Limits {
    Limits {
        dictation_seconds: 3600,
        meeting_seconds: 3 * 3600,
        text_microdollars: 500_000,
        transcription_tokens: 300,
        active_meeting_tokens: 3,
    }
}

fn nothing_used() -> Today {
    Today {
        dictation_seconds: 0,
        meeting_mic_seconds: 0,
        meeting_system_seconds: 0,
        text_microdollars: 0,
        transcription_tokens: 0,
        active_meeting_tokens: 0,
        resets_at: RESETS_AT,
    }
}

fn trial() -> Access {
    Access::TrialUntil(NOW + Duration::days(10))
}

fn dictation(access: Access, today: &Today) -> Result<u32, Refusal> {
    quota::transcription_seconds(access, today, &limits(), Stream::Dictation, 600, NOW)
}

#[test]
fn plans_map_to_their_access() {
    let end = NOW + Duration::days(15);
    assert_eq!(Access::of("trial", end), Access::TrialUntil(end));
    assert_eq!(Access::of("friend", end), Access::Unlimited);
    assert_eq!(Access::of("expired", end), Access::Over);
    assert_eq!(Access::of("paid", end), Access::Daily);
    assert_eq!(Access::of("a-plan-from-a-newer-release", end), Access::Daily);
}

#[test]
fn the_trial_ends_exactly_at_its_end() {
    let end = NOW + Duration::days(15);
    let at = |now| {
        quota::transcription_seconds(
            Access::TrialUntil(end),
            &nothing_used(),
            &limits(),
            Stream::Dictation,
            600,
            now,
        )
    };

    assert_eq!(at(end - Duration::seconds(1)), Ok(600));
    assert_eq!(at(end), Err(Refusal::TrialOver));
    assert_eq!(
        quota::messages(Access::TrialUntil(end), &nothing_used(), &limits(), end),
        Err(Refusal::TrialOver)
    );
    assert_eq!(dictation(Access::Over, &nothing_used()), Err(Refusal::TrialOver));
}

#[test]
fn a_token_never_allows_more_than_what_is_left_today() {
    let today = Today {
        dictation_seconds: 3300,
        ..nothing_used()
    };

    assert_eq!(dictation(trial(), &today), Ok(300));
    assert_eq!(dictation(trial(), &nothing_used()), Ok(600));
}

#[test]
fn an_exhausted_stream_is_refused_until_midnight_in_paris() {
    let today = Today {
        dictation_seconds: 3600,
        ..nothing_used()
    };

    assert_eq!(
        dictation(trial(), &today),
        Err(Refusal::DailyLimitReached { resets_at: RESETS_AT })
    );
    let meeting = quota::transcription_seconds(trial(), &today, &limits(), Stream::MeetingMic, 4 * 3600, NOW);
    assert_eq!(meeting, Ok(3 * 3600), "each stream has its own allowance, capped by it");
}

#[test]
fn the_two_meeting_streams_count_separately() {
    let today = Today {
        meeting_mic_seconds: 3 * 3600,
        ..nothing_used()
    };

    let mic = quota::transcription_seconds(trial(), &today, &limits(), Stream::MeetingMic, 4 * 3600, NOW);
    let system = quota::transcription_seconds(trial(), &today, &limits(), Stream::MeetingSystem, 4 * 3600, NOW);

    assert!(matches!(mic, Err(Refusal::DailyLimitReached { .. })));
    assert_eq!(system, Ok(3 * 3600));
}

#[test]
fn at_most_300_tokens_a_day() {
    let today = Today {
        transcription_tokens: 299,
        ..nothing_used()
    };
    assert!(dictation(trial(), &today).is_ok());

    let today = Today {
        transcription_tokens: 300,
        ..nothing_used()
    };
    assert_eq!(
        dictation(trial(), &today),
        Err(Refusal::DailyLimitReached { resets_at: RESETS_AT })
    );
}

#[test]
fn at_most_three_active_meeting_tokens() {
    let today = Today {
        active_meeting_tokens: 3,
        ..nothing_used()
    };

    let meeting = quota::transcription_seconds(trial(), &today, &limits(), Stream::MeetingSystem, 4 * 3600, NOW);

    assert_eq!(meeting, Err(Refusal::TooManyActiveMeetings));
    assert!(dictation(trial(), &today).is_ok(), "dictation is not a meeting");
}

#[test]
fn text_stops_once_the_day_s_budget_is_spent() {
    let spent = Today {
        text_microdollars: 500_000,
        ..nothing_used()
    };
    let almost = Today {
        text_microdollars: 499_999,
        ..nothing_used()
    };

    assert_eq!(quota::messages(trial(), &almost, &limits(), NOW), Ok(()));
    assert_eq!(
        quota::messages(trial(), &spent, &limits(), NOW),
        Err(Refusal::DailyLimitReached { resets_at: RESETS_AT })
    );
}

#[test]
fn opus_is_counted_at_its_price() {
    let haiku = quota::cost_microdollars("claude-haiku-5-5", 1_000_000, 1_000_000);
    let opus = quota::cost_microdollars("claude-opus-5-5", 1_000_000, 1_000_000);

    assert_eq!(haiku, 100_000 + 500_000);
    assert_eq!(opus, 4_000_000 + 20_000_000);
    assert_eq!(
        quota::cost_microdollars("claude-some-future-model", 1_000_000, 0),
        4_000_000
    );
    assert_eq!(
        quota::cost_microdollars("claude-haiku-5-5", 1, 0),
        1,
        "a started micro-dollar counts"
    );
}

#[test]
fn a_friend_has_no_limit_and_no_trial() {
    let today = Today {
        dictation_seconds: 99_999,
        text_microdollars: 99_999_999,
        transcription_tokens: 9_999,
        active_meeting_tokens: 99,
        ..nothing_used()
    };

    assert_eq!(dictation(Access::Unlimited, &today), Ok(600));
    assert_eq!(quota::messages(Access::Unlimited, &today, &limits(), NOW), Ok(()));
    let summary = quota::summary(Access::Unlimited, &today, &limits(), NOW);
    assert!(summary.limits.is_none());
    assert_eq!(summary.trial_days_left, None);
}

#[test]
fn the_summary_counts_trial_days_left_and_the_longer_meeting_stream() {
    let today = Today {
        meeting_mic_seconds: 1200,
        meeting_system_seconds: 1500,
        ..nothing_used()
    };
    let end = NOW + Duration::days(14) + Duration::hours(1);

    let summary = quota::summary(Access::TrialUntil(end), &today, &limits(), NOW);

    assert_eq!(summary.trial_days_left, Some(15), "a started day counts");
    assert_eq!(summary.today.meeting_seconds, 1500);
    assert_eq!(summary.limits.unwrap().meeting_seconds, 3 * 3600);
    let over = quota::summary(Access::TrialUntil(NOW - Duration::hours(1)), &today, &limits(), NOW);
    assert_eq!(over.trial_days_left, Some(0));
}
