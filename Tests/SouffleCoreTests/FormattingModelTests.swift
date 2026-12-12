import SouffleCore
import Testing

@Suite("FormattingModel")
struct FormattingModelTests {
    @Test("Unknown or missing preference falls back to the fast model")
    func defaultModel() {
        #expect(FormattingModel(storedValue: nil) == .fast)
        #expect(FormattingModel(storedValue: "claude-old") == .fast)
        #expect(FormattingModel(storedValue: "claude-opus-5-5") == .careful)
    }

    @Test("Only Opus is sent the server-side fallback")
    func fallback() {
        #expect(!FormattingModel.fast.acceptsServerFallback)
        #expect(FormattingModel.careful.acceptsServerFallback)
    }
}
