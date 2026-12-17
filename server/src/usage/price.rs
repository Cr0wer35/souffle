//! What a call costs us, in millionths of a dollar, at the providers' prices.

/// The tokens of one Anthropic call, the three parts of its prompt apart.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Tokens {
    /// Outside the cache.
    pub input: u64,
    pub cache_written: u64,
    pub cache_read: u64,
    pub output: u64,
}

impl Tokens {
    pub fn prompt(&self) -> u64 {
        self.input
            .saturating_add(self.cache_written)
            .saturating_add(self.cache_read)
    }
}

/// Cents per million tokens.
struct Rate {
    input_cents: u64,
    output_cents: u64,
}

struct Price {
    model: &'static str,
    rate: Rate,
    /// The whole call moves to this rate when its prompt, cache included, is longer than this many tokens.
    long_prompt: Option<(u64, Rate)>,
    /// A token read from the cache costs this many times less than a fresh one.
    cache_read_divisor: u64,
}

/// Anthropic's prices, read on 2026-12-14 (platform.claude.com/docs/en/about-claude/pricing). Sonnet 5 may answer in
/// place of Sonnet 5.5 (`fallbacks`).
const PRICES: [Price; 3] = [
    Price {
        model: "claude-haiku-5-5",
        rate: Rate {
            input_cents: 10,
            output_cents: 50,
        },
        long_prompt: Some((
            100_000,
            Rate {
                input_cents: 50,
                output_cents: 250,
            },
        )),
        cache_read_divisor: 10,
    },
    Price {
        model: "claude-sonnet-5-5",
        rate: Rate {
            input_cents: 200,
            output_cents: 1000,
        },
        long_prompt: None,
        cache_read_divisor: 20,
    },
    Price {
        model: "claude-sonnet-5",
        rate: Rate {
            input_cents: 200,
            output_cents: 1000,
        },
        long_prompt: None,
        cache_read_divisor: 10,
    },
];
/// The dearest model Anthropic still serves itself, Fable 5: the price of a model we do not know.
const UNKNOWN: Price = Price {
    model: "claude-fable-5",
    rate: Rate {
        input_cents: 1000,
        output_cents: 5000,
    },
    long_prompt: None,
    cache_read_divisor: 10,
};
/// 1 cent per million tokens is 0.01 micro-dollar per token.
const CENTS_PER_MICRODOLLAR_TOKEN: u64 = 100;

/// Rounded up. A token kept in the cache for five minutes costs a quarter more than a fresh one.
pub fn text_microdollars(model: &str, tokens: &Tokens) -> u64 {
    let price = PRICES.iter().find(|price| price.model == model).unwrap_or(&UNKNOWN);
    let rate = match &price.long_prompt {
        Some((threshold, long)) if tokens.prompt() > *threshold => long,
        _ => &price.rate,
    };
    let written = tokens.cache_written.saturating_mul(5).div_ceil(4);
    let read = tokens.cache_read.div_ceil(price.cache_read_divisor);
    let input = tokens.input.saturating_add(written).saturating_add(read);
    input
        .saturating_mul(rate.input_cents)
        .saturating_add(tokens.output.saturating_mul(rate.output_cents))
        .div_ceil(CENTS_PER_MICRODOLLAR_TOKEN)
}

/// ElevenLabs realtime transcription, billed per second: 0.22 $ per hour, and 0.05 $ for the words of the personal
/// dictionary (`keyterms`), which the app sends itself: every hour is counted as if it had them.
const AUDIO_MICRODOLLARS_PER_HOUR: u64 = 270_000;

/// Rounded up.
pub fn audio_microdollars(seconds: u32) -> u64 {
    (u64::from(seconds) * AUDIO_MICRODOLLARS_PER_HOUR).div_ceil(3600)
}
