//! What an Anthropic answer cost, read from the answer itself, whole or streamed. Its text is never looked at.

use serde::Deserialize;

use crate::usage::quota;

/// What the quota needs from an answer: the model that actually answered (fallbacks may change it) and tokens.
#[derive(Debug, Default, Deserialize)]
pub struct AnswerUsage {
    pub model: Option<String>,
    #[serde(default)]
    pub usage: Tokens,
}

#[derive(Debug, Default, Deserialize)]
pub struct Tokens {
    /// Outside the cache only.
    pub input_tokens: Option<i32>,
    pub cache_creation_input_tokens: Option<i32>,
    pub cache_read_input_tokens: Option<i32>,
    pub output_tokens: Option<i32>,
}

impl AnswerUsage {
    pub fn of(answer: &[u8]) -> Self {
        serde_json::from_slice(answer).unwrap_or_default()
    }

    /// The input as recorded: tokens written to or read from the cache count for what they cost, so one number
    /// per row is enough.
    pub fn billed_input(&self) -> Option<i32> {
        let count = |tokens: Option<i32>| u64::try_from(tokens.unwrap_or(0)).unwrap_or(0);
        let fresh = count(Some(self.usage.input_tokens?));
        let written = count(self.usage.cache_creation_input_tokens);
        let read = count(self.usage.cache_read_input_tokens);
        let billed = quota::input_equivalent(self.model.as_deref().unwrap_or(""), fresh, written, read);
        Some(i32::try_from(billed).unwrap_or(i32::MAX))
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
    MessageDelta {
        #[serde(default)]
        usage: Tokens,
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

    pub fn usage(self) -> AnswerUsage {
        self.seen
    }

    fn end_line(&mut self) {
        let event = self.line.strip_prefix(b"data:").map(serde_json::from_slice::<Event>);
        match event {
            Some(Ok(Event::MessageStart { message })) => self.seen = message,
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

impl Tokens {
    /// The counts of a later event are totals: they replace the earlier ones, where given.
    fn update(&mut self, later: Self) {
        let Self {
            input_tokens,
            cache_creation_input_tokens,
            cache_read_input_tokens,
            output_tokens,
        } = later;
        self.input_tokens = input_tokens.or(self.input_tokens);
        self.cache_creation_input_tokens = cache_creation_input_tokens.or(self.cache_creation_input_tokens);
        self.cache_read_input_tokens = cache_read_input_tokens.or(self.cache_read_input_tokens);
        self.output_tokens = output_tokens.or(self.output_tokens);
    }
}
