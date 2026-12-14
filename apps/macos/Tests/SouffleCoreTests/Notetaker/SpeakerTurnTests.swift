import Testing
@testable import SouffleCore

@Suite("Speaker turns as they are read")
struct SpeakerTurnTests {
    private func turn(_ text: String, _ source: TranscriptSource = .system, _ speaker: Int? = 1) -> SpeakerTurn {
        SpeakerTurn(source: source, speakerIndex: speaker, startMs: 0, endMs: 1, text: text)
    }

    private let sentence = "Un deux trois quatre cinq six sept huit neuf dix onze douze treize quatorze quinze."

    @Test func aLongTurnIsCutAtTheEndOfASentence() {
        let text = Array(repeating: sentence, count: 5).joined(separator: " ")
        let paragraphs = turn(text).paragraphs
        #expect(paragraphs.count == 2)
        #expect(paragraphs.joined(separator: " ") == text)
        #expect(paragraphs.allSatisfy { $0.hasSuffix(".") })
        #expect(turn("Oui. Non. D’accord\u{00A0}?").paragraphs == ["Oui. Non. D’accord\u{00A0}?"])
        #expect(turn("").paragraphs.isEmpty)
    }

    /// En direct, ce qui est lu ne saute pas : seul le dernier paragraphe change quand un mot arrive.
    @Test func closedParagraphsNeverMove() {
        let words = Array(repeating: sentence, count: 8).joined(separator: " ").split(separator: " ")
        var before: [String] = []
        for count in 1...words.count {
            let now = turn(words.prefix(count).joined(separator: " ")).paragraphs
            #expect(now.starts(with: before.dropLast()))
            before = now
        }
    }

    @Test func theBadgeIsTheInitialOfTheNameOrTheNumberOfTheVoice() {
        #expect(turn("", .microphone, nil).badge() == "M")
        #expect(turn("").badge() == "3")
        #expect(turn("").badge(names: [1: "élodie Martin"]) == "É")
        #expect(turn("", .system, nil).badge() == "?")
    }
}
