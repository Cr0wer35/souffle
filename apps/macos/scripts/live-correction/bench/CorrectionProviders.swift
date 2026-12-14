extension Provider {
    /// Candidates for the correction and the dictation (`docs/research/language-models.md`, jobs A and B): the least thinking each accepts.
    static let correction: [Provider] = [
        .openRouter("haiku", "anthropic/claude-haiku-5.5", at: "anthropic", thinking: "none"),
        .openRouter("mistral-small-4", "mistralai/mistral-small-2603", at: "mistral", thinking: "none"),
        .openRouter("deepseek-chez-mistral", "deepseek/deepseek-v4.1-flash-1017", at: "mistral", thinking: "none"),
        .openRouter("gemini-flash-lite", "google/gemini-3.5-flash-lite", at: "google-vertex/global", thinking: "minimal"),
        .openRouter("gpt-6-luna", "openai/gpt-6-luna", at: "openai", thinking: "none"),
        // Same weights as at OVHcloud, at full precision: theirs are cut to 4 bits.
        .openRouter("gemma-4", "google/gemma-4-26b-a4b-it", at: "parasail", thinking: nil),
        // A whole answer went into its reasoning on 2026-12-14; OVHcloud's catalogue offers `low`, `medium` and `high` only.
        .ovh("ovh-gemma-4", "gemma-4-26b-a4b", price: (0.10, 0.41), options: ["reasoning_effort": "low"], spareTokens: 1_000),
        .ovh("ovh-mistral-small-3.2", "Mistral-Small-3.2-24B-Instruct-2506", price: (0.10, 0.31)),
    ]
}
