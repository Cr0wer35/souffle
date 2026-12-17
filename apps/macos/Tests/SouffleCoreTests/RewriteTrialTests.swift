import SouffleCore
import Testing

@Suite("RewriteTrial")
struct RewriteTrialTests {
    private static let sample = "On se voit demain ?"

    @Test("Only a text the dictation rewrote counts", arguments: [
        (sample, false, RewriteTrial.waiting), (sample, true, .waiting), ("À demain ?", true, .rewritten), ("", true, .missed),
        ("On se voit plus court demain ?", false, .missed), ("Plus court.", false, .missed), (sample + " Plus court.", false, .missed),
    ])
    func outcome(text: String, rewrote: Bool, expected: RewriteTrial) {
        #expect(RewriteTrial(sample: Self.sample, text: text, rewrote: rewrote) == expected)
    }
}
