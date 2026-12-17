//! What an Anthropic answer cost, read from the answer itself, whole or streamed. Its text is never looked at.
//! An answer that does not say is counted at the most it could have cost: the provider may bill what we never received.

use serde::Deserialize;

use super::allowlist::AllowedRequest;
use crate::usage::price::{self, Tokens};
use crate::usage::record::TextUsage;

/// The model that actually answered (fallbacks may change it) and its tokens.
#[derive(Debug, Default, Deserialize)]
pub struct AnswerUsage {
    model: Option<String>,
    #[serde(default)]
    usage: Counts,
}

#[derive(Debug, Default, Deserialize)]
struct Counts {
    /// Outside the cache only.
    input_tokens: Option<u64>,
    cache_creation_input_tokens: Option<u64>,
    cache_read_input_tokens: Option<u64>,
    output_tokens: Option<u64>,
    /// Each attempt behind the answer, when there were several: the totals above may only tell the last one.
    #[serde(default)]
    iterations: Option<Vec<Iteration>>,
}

#[derive(Debug, Deserialize)]
struct Iteration {
    model: Option<String>,
    #[serde(flatten)]
    counts: Counts,
}

impl AnswerUsage {
    /// The usage of a whole answer, or of a request that never got one (`answer` empty or unreadable).
    pub fn of(answer: &[u8]) -> Self {
        serde_json::from_slice(answer).unwrap_or_default()
    }

    /// What to record for `request`. Without a count of its words, the answer is counted as long as it was allowed to be;
    /// without a count of the prompt, the prompt is estimated.
    pub fn charge(self, request: &AllowedRequest) -> TextUsage {
        let Self { model, usage } = self;
        let model = model.unwrap_or_else(|| request.model.clone());
        let tokens = Tokens {
            input: usage.input_tokens.unwrap_or_else(|| estimated_prompt(request)),
            output: usage.output_tokens.unwrap_or(request.max_tokens),
            ..usage.tokens()
        };
        let cost = price::text_microdollars(&model, &tokens).max(usage.cost_of_iterations(&model));
        TextUsage {
            input_tokens: Some(tokens.prompt()),
            output_tokens: Some(tokens.output),
            cost_microdollars: cost,
            model: Some(model),
            is_a_guess: usage.input_tokens.is_none(),
        }
    }
}

/// The most a call can cost, known before it leaves: a token is never shorter than a byte, and all the prompt could go
/// to the cache, which costs the most.
pub fn at_most_microdollars(request: &AllowedRequest) -> u64 {
    let tokens = Tokens {
        cache_written: request.body.to_string().len() as u64,
        output: request.max_tokens,
        ..Tokens::default()
    };
    price::text_microdollars(&request.model, &tokens)
}

/// Three bytes of JSON a token: French is nearer four, so this is above the truth.
fn estimated_prompt(request: &AllowedRequest) -> u64 {
    (request.body.to_string().len() as u64).div_ceil(3)
}

impl Counts {
    fn tokens(&self) -> Tokens {
        Tokens {
            input: self.input_tokens.unwrap_or(0),
            cache_written: self.cache_creation_input_tokens.unwrap_or(0),
            cache_read: self.cache_read_input_tokens.unwrap_or(0),
            output: self.output_tokens.unwrap_or(0),
        }
    }

    /// An attempt that names no model is priced as the one that answered.
    fn cost_of_iterations(&self, model: &str) -> u64 {
        let iterations = self.iterations.iter().flatten();
        iterations
            .map(|one| price::text_microdollars(one.model.as_deref().unwrap_or(model), &one.counts.tokens()))
            .fold(0, u64::saturating_add)
    }

    /// The counts of a later event are totals: they replace the earlier ones, where given.
    fn update(&mut self, later: Self) {
        let Self {
            input_tokens,
            cache_creation_input_tokens,
            cache_read_input_tokens,
            output_tokens,
            iterations,
        } = later;
        self.input_tokens = input_tokens.or(self.input_tokens);
        self.cache_creation_input_tokens = cache_creation_input_tokens.or(self.cache_creation_input_tokens);
        self.cache_read_input_tokens = cache_read_input_tokens.or(self.cache_read_input_tokens);
        self.output_tokens = output_tokens.or(self.output_tokens);
        self.iterations = iterations.or(self.iterations.take());
    }
}

/// Reads the model and the tokens of a streamed answer while it goes by, whatever the size of its pieces.
#[derive(Default)]
pub struct StreamMeter {
    line: Vec<u8>,
    seen: AnswerUsage,
}

#[derive(Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
enum Event {
    MessageStart {
        message: AnswerUsage,
    },
    ContentBlockStart {
        content_block: Block,
    },
    /// Last, with the total written.
    MessageDelta {
        #[serde(default)]
        usage: Counts,
    },
    #[serde(other)]
    Other,
}

/// A `fallback` block says that another model takes over from here.
#[derive(Deserialize)]
struct Block {
    to: Option<Model>,
}

#[derive(Deserialize)]
struct Model {
    model: String,
}

impl StreamMeter {
    pub fn read(&mut self, piece: &[u8]) {
        for part in piece.split_inclusive(|byte| *byte == b'\n') {
            self.line.extend_from_slice(part);
            if part.ends_with(b"\n") {
                self.end_line();
            }
        }
    }

    /// Without the count of its end, a stream was cut: its output is unknown (`AnswerUsage::charge`).
    pub fn usage(self) -> AnswerUsage {
        self.seen
    }

    fn end_line(&mut self) {
        let event = self.line.strip_prefix(b"data:").map(serde_json::from_slice::<Event>);
        match event {
            Some(Ok(Event::MessageStart { mut message })) => {
                // Un jeton annoncé avant le premier mot : ce n'est pas la longueur de la réponse.
                message.usage.output_tokens = None;
                self.seen = message;
            }
            Some(Ok(Event::ContentBlockStart {
                content_block: Block { to: Some(next) },
            })) => {
                self.seen.model = Some(next.model);
            }
            Some(Ok(Event::MessageDelta { usage })) => self.seen.usage.update(usage),
            _ => {}
        }
        self.line.clear();
    }
}
