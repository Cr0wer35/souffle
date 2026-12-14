import SouffleCore
import Testing

@Suite("FormattingModel")
struct FormattingModelTests {
    @Test("Unknown or missing preference falls back to the fast model")
    func defaultModel() {
        #expect(FormattingModel(storedValue: nil) == .fast)
        #expect(FormattingModel(storedValue: "claude-old") == .fast)
        #expect(FormattingModel(storedValue: "claude-sonnet-5-5") == .careful)
    }

    @Test("Who had chosen « Soignée » when it was Opus keeps it")
    func formerCareful() {
        #expect(FormattingModel(storedValue: "claude-opus-5-5") == .careful)
    }

    @Test("Only Sonnet is sent the server-side fallback")
    func fallback() {
        #expect(!FormattingModel.fast.acceptsServerFallback)
        #expect(FormattingModel.careful.acceptsServerFallback)
    }
}

@Suite("FormattingModel thinking")
struct FormattingModelThinkingTests {
    @Test("Thinking is turned off only for Haiku, which accepts it at low effort")
    func thinking() {
        #expect(FormattingModel.fast.allowsDisablingThinking)
        #expect(!FormattingModel.careful.allowsDisablingThinking)
    }
}
