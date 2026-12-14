//! The providers' prices, in micro-dollars.

use crate::usage::budget::token_microdollars;
use crate::usage::price::{Tokens, audio_microdollars, text_microdollars};
use crate::usage::record::Stream;

const MILLION: u64 = 1_000_000;

fn fresh(input: u64, output: u64) -> Tokens {
    Tokens {
        input,
        output,
        ..Tokens::default()
    }
}

#[test]
fn each_model_has_its_price_and_an_unknown_one_the_dearest() {
    let cost = |model| text_microdollars(model, &fresh(100_000, 100_000));

    assert_eq!(cost("claude-haiku-5-5"), (100_000 + 500_000) / 10);
    assert_eq!(cost("claude-sonnet-5-5"), (2_000_000 + 10_000_000) / 10);
    assert_eq!(cost("claude-sonnet-5"), (2_000_000 + 10_000_000) / 10);
    assert_eq!(cost("claude-some-future-model"), (10_000_000 + 50_000_000) / 10);
    assert_eq!(
        text_microdollars("claude-haiku-5-5", &fresh(1, 0)),
        1,
        "a started micro-dollar counts"
    );
}

#[test]
fn a_long_prompt_moves_the_whole_haiku_call_to_its_second_price() {
    let cost = |input, output| text_microdollars("claude-haiku-5-5", &fresh(input, output));

    assert_eq!(cost(100_000, 1000), 10_000 + 500);
    assert_eq!(cost(100_001, 1000), 50_001 + 2500);
    assert_eq!(
        text_microdollars("claude-sonnet-5-5", &fresh(MILLION, 0)),
        2_000_000,
        "Sonnet has one price"
    );
}

#[test]
fn the_second_price_looks_at_all_the_prompt_before_the_cache_lightens_it() {
    let mostly_cached = Tokens {
        input: 1000,
        cache_read: 100_000,
        ..Tokens::default()
    };

    // (1000 + 100 000 ÷ 10) à 0,50 $ le million.
    assert_eq!(text_microdollars("claude-haiku-5-5", &mostly_cached), 5500);
}

#[test]
fn the_cache_costs_a_quarter_more_to_write_and_a_fraction_to_read() {
    let cached = Tokens {
        input: 100,
        cache_written: 400,
        cache_read: 2000,
        output: 0,
    };

    assert_eq!(text_microdollars("claude-sonnet-5-5", &cached), (100 + 500 + 100) * 2);
    assert_eq!(text_microdollars("claude-sonnet-5", &cached), (100 + 500 + 200) * 2);
}

#[test]
fn audio_is_billed_by_the_second() {
    assert_eq!(audio_microdollars(3600), 220_000);
    assert_eq!(audio_microdollars(1), 62);
    assert_eq!(audio_microdollars(0), 0);
}

#[test]
fn saying_a_socket_was_not_used_does_not_take_it_out_of_the_budget() {
    let meeting = |reported| token_microdollars(Stream::MeetingMic, 1800, reported);
    let dictation = |reported| token_microdollars(Stream::Dictation, 600, reported);

    for reported in [None, Some(0), Some(60), Some(1800)] {
        assert_eq!(meeting(reported), audio_microdollars(1800), "{reported:?}");
    }
    assert_eq!(dictation(None), audio_microdollars(600));
    assert_eq!(dictation(Some(0)), audio_microdollars(120));
    assert_eq!(dictation(Some(300)), audio_microdollars(300));
    // Un reste de journée plus court que le plancher ne compte pas plus qu'il ne permet.
    assert_eq!(
        token_microdollars(Stream::Dictation, 45, Some(0)),
        audio_microdollars(45)
    );
}
