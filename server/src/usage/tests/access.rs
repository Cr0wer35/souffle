//! Who may use what, in the order the rules apply.

use time::macros::datetime;
use time::{Duration, OffsetDateTime};

use super::quota::{allowances, nothing_used};
use crate::usage::access::{Access, FRIEND, Rights};
use crate::usage::quota::{Refusal, StreamUse, Today};
use crate::usage::summary::Summary;

const NOW: OffsetDateTime = datetime!(2026-12-12 10:00 UTC);

fn in_trial() -> Rights {
    Rights {
        blocked_at: None,
        free_until: None,
        trial_ends_at: NOW + Duration::days(10),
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
    assert_eq!(Access::of(&rights, until), Access::Over);
    let trial_outlasts = Rights {
        free_until: Some(NOW),
        ..in_trial()
    };
    assert_eq!(Access::of(&trial_outlasts, NOW).plan(), "trial");
}

#[test]
fn the_trial_ends_exactly_at_its_end_and_then_nothing_is_allowed() {
    let rights = in_trial();
    let end = rights.trial_ends_at;

    assert_eq!(
        Access::of(&rights, end - Duration::seconds(1)),
        Access::Trial { ends_at: end }
    );
    let over = Access::of(&rights, end);
    assert_eq!(over, Access::Over);
    assert_eq!(over.plan(), "expired");
    assert_eq!(over.limits(&allowances()).err(), Some(Refusal::TrialOver));
}

#[test]
fn the_summary_counts_trial_days_left_and_the_longer_meeting_stream() {
    let seconds = |seconds| StreamUse { seconds, tokens: 1 };
    let today = Today {
        meeting_mic: seconds(1200),
        meeting_system: seconds(1500),
        ..nothing_used()
    };
    let ends_at = NOW + Duration::days(14) + Duration::hours(1);

    let summary = Summary::of(Access::Trial { ends_at }, &today, &allowances(), NOW);

    assert_eq!(summary.trial_days_left, Some(15), "a started day counts");
    assert_eq!(summary.today.meeting_seconds, 1500);
    assert_eq!(summary.limits.unwrap().meeting_seconds, 3 * 3600);
}

#[test]
fn the_summary_shows_no_limits_to_who_may_use_nothing() {
    let summary = |access| Summary::of(access, &nothing_used(), &allowances(), NOW);

    let over = summary(Access::Over);
    assert!(over.limits.is_none());
    assert_eq!(over.trial_days_left, Some(0));
    let blocked = summary(Access::Blocked);
    assert!(blocked.limits.is_none());
    assert_eq!(blocked.trial_days_left, None);
}
