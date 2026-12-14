extension Provider {
    /// Candidates for the report of a meeting (`docs/research/language-models.md`, job C). Opus, the app's model until then, is the
    /// reference: Mathis finds it too expensive for a report (2026-12-14).
    static let reports: [Provider] = [
        .openRouter("opus", "anthropic/claude-opus-5.5", at: "anthropic", thinking: "low"),
        .openRouter("sonnet", "anthropic/claude-sonnet-5.5", at: "anthropic", thinking: "low"),
        .openRouter("haiku", "anthropic/claude-haiku-5.5", at: "anthropic", thinking: "low"),
        .openRouter("deepseek-chez-mistral", "deepseek/deepseek-v4.1-flash-1017", at: "mistral", thinking: "low"),
        // Mistral's own pages refuse `none`; OpenRouter lists `none` and `high`.
        .openRouter("mistral-large-4", "mistralai/mistral-large-4-0", at: "mistral", thinking: "high"),
        .openRouter("mistral-small-4", "mistralai/mistral-small-2603", at: "mistral", thinking: "high"),
        .openRouter("gemini-4-hydrogen", "google/gemini-4-hydrogen", at: "google-vertex/global", thinking: "low"),
        .openRouter("gpt-6-luna", "openai/gpt-6-luna", at: "openai", thinking: "low"),
        .ovh("ovh-deepseek", "DeepSeek-V4.1-Flash-1017", price: (0.31, 1.25)),
    ]

    /// The same model for the `claude` command line, which needs no key.
    var commandLineModel: String? { ["opus": "claude-opus-5-5", "sonnet": "claude-sonnet-5-5", "haiku": "claude-haiku-5-5"][name] }
}
