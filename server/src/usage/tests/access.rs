//! Who may use what, in the order the rules apply.

use time::macros::datetime;
use time::{Duration, OffsetDateTime};

use super::quota::{allowances, nothing_used};
use crate::usage::access::{Access, FREE, FRIEND, Rights, SUBSCRIBER};
use crate::usage::budget::Budget;
use crate::usage::free_week::FreeWeek;
use crate::usage::quota::{Refusal, Span, StreamUse, Used};

const NOW: OffsetDateTime = datetime!(2026-12-12 10:00 UTC);

fn in_trial() -> Rights {
    Rights {
        blocked_at: None,
        free_until: None,
        trial_ends_at: NOW + Duration::days(10),
        free_week_started_at: None,
        paid_until: None,
        lifetime_at: None,
    }
}

#[test]
fn a_block_wins_over_everything() {
    let rights = Rights {
        blocked_at: Some(NOW - Duration::days(1)),
        free_until: Some(NOW + Duration::days(30)),
        ..in_trial()
    };

    let access = Access::of(&rights, NOW);

    assert_eq!(access, Access::Blocked);
    assert_eq!(access.plan(), "blocked");
    assert_eq!(access.limits(&allowances()).err(), Some(Refusal::Blocked));
}

#[test]
fn a_friend_has_wide_limits_until_its_date_then_what_is_left_of_its_trial() {
    let until = NOW + Duration::days(30);
    let rights = Rights {
        free_until: Some(until),
        ..in_trial()
    };

    assert_eq!(Access::of(&rights, NOW), Access::Friend);
    let limits = allowances();
    let limits = Access::Friend.limits(&limits).unwrap();
    assert_eq!(limits.dictation_seconds, FRIEND.dictation_seconds);
    assert_eq!(Access::of(&rights, until), Access::Free { week: None });
    let trial_outlasts = Rights {
        free_until: Some(NOW),
        ..in_trial()
    };
    assert_eq!(Access::of(&trial_outlasts, NOW).plan(), "trial");
}

#[test]
fn the_free_part_begins_exactly_at_the_end_of_the_trial() {
    let rights = in_trial();
    let end = rights.trial_ends_at;

    let last = Access::of(&rights, end - Duration::seconds(1));
    let after = Access::of(&rights, end);

    assert_eq!(last, Access::Trial { ends_at: end });
    assert_eq!((last.budget(), last.span(NOW)), (Some(Budget::Trials), Span::Day));
    assert_eq!(after, Access::Free { week: None });
    assert_eq!((after.plan(), after.budget()), ("free", Some(Budget::Free)));
    let limits = allowances();
    assert_eq!(after.limits(&limits).unwrap().dictation_seconds, FREE.dictation_seconds);
}

#[test]
fn a_free_week_lasts_seven_days_then_waits_for_the_next_use() {
    let started = |ago: Duration| {
        let rights = Rights {
            trial_ends_at: NOW - Duration::days(30),
            free_week_started_at: Some(NOW - ago),
            ..in_trial()
        };
        Access::of(&rights, NOW)
    };
    let week = |starts_at| Span::Week {
        starts_at,
        resets_at: starts_at + Duration::days(7),
    };
    let almost = Duration::days(7) - Duration::seconds(1);

    assert_eq!(started(almost).span(NOW), week(NOW - almost));
    assert_eq!(started(Duration::days(7)), Access::Free { week: None });
    assert_eq!(started(Duration::days(7)).span(NOW), week(NOW));
}

#[test]
fn what_is_left_of_the_week_in_words_and_in_the_longer_meeting_stream() {
    let seconds = |seconds| StreamUse { seconds, tokens: 1 };
    let used = Used {
        dictation: seconds(59),
        meeting_mic: seconds(1200),
        meeting_system: seconds(1500),
        ..nothing_used()
    };
    let too_much = Used {
        dictation: seconds(700),
        meeting_mic: seconds(1801),
        ..nothing_used()
    };

    let week = FreeWeek::of(true, &FREE, &used);
    assert_eq!((week.words_left, week.meeting_seconds_left), (870, 300));
    assert_eq!(week.resets_at, Some(used.resets_at));
    let over = FreeWeek::of(true, &FREE, &too_much);
    assert_eq!((over.words_left, over.meeting_seconds_left), (0, 0));
    let untouched = FreeWeek::of(false, &FREE, &nothing_used());
    assert_eq!((untouched.words_left, untouched.resets_at), (1000, None));
}

/// Who pays depends on nobody: neither the week nor a budget shared with others stops them.
#[test]
fn paying_wins_over_all_but_a_block_and_shares_no_budget() {
    let over = NOW - Duration::days(1);
    let subscribed = Rights {
        trial_ends_at: over,
        free_until: Some(NOW + Duration::days(30)),
        paid_until: Some(NOW + Duration::days(20)),
        ..in_trial()
    };
    let for_life = Rights {
        lifetime_at: Some(over),
        ..subscribed
    };
    for (rights, plan) in [(subscribed, "subscriber"), (for_life, "lifetime")] {
        let access = Access::of(&rights, NOW);
        assert_eq!(access.plan(), plan);
        assert_eq!(access.budget(), None, "{plan}");
        assert_eq!(access.span(NOW), Span::Day, "{plan}");
        assert_eq!(
            access.limits(&allowances()).unwrap().dictation_seconds,
            SUBSCRIBER.dictation_seconds
        );
        let blocked = Rights {
            blocked_at: Some(over),
            ..rights
        };
        assert_eq!(Access::of(&blocked, NOW), Access::Blocked);
    }
}

#[test]
fn a_subscription_ends_exactly_when_what_is_paid_is_used() {
    let until = NOW + Duration::days(20);
    let rights = Rights {
        trial_ends_at: NOW - Duration::days(1),
        paid_until: Some(until),
        ..in_trial()
    };
    assert_eq!(Access::of(&rights, until - Duration::SECOND), Access::Subscriber);
    assert_eq!(Access::of(&rights, until), Access::Free { week: None });
}
