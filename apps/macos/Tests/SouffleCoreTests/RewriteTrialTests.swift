import SouffleCore
import Testing

@Suite("RewriteTrial")
struct RewriteTrialTests {
    private static let sample = "On se voit demain ?"

    @Test("Only a text that took the place of the sample counts as rewritten", arguments: [
        (sample, RewriteTrial.waiting), ("À demain ?", .rewritten), ("", .missed), (" \n", .missed),
        (sample + " Plus court.", .missed), ("Plus court. " + sample, .missed),
    ])
    func outcome(text: String, expected: RewriteTrial) {
        #expect(RewriteTrial(sample: Self.sample, text: text) == expected)
    }
}
