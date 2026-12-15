import Foundation
import SouffleCore
import Testing

@Suite("Comment avez-vous connu Souffle ?")
struct HeardFromTests {
    private func json(_ answer: HeardFrom) throws -> String {
        String(decoding: try SouffleAPIRequest.encode(answer), as: UTF8.self)
    }

    @Test("The six answers carry the codes the server knows")
    func codes() {
        #expect(HeardFrom.Source.allCases.map(\.rawValue)
            == ["google", "word_of_mouth", "linkedin", "article", "association", "other"])
    }

    @Test("A chosen answer is sent without words")
    func plain() throws {
        #expect(try json(HeardFrom(.google)) == #"{"source":"google"}"#)
        #expect(HeardFrom(.linkedin, detail: "par une amie").detail == nil, "words go with « Autre » only")
    }

    @Test("The words of « Autre » are trimmed, and blank ones are none")
    func other() throws {
        #expect(try json(HeardFrom(.other, detail: "  Un podcast  ")) == #"{"detail":"Un podcast","source":"other"}"#)
        #expect(HeardFrom(.other, detail: " \n ").detail == nil)
    }

    @Test("At most 80 characters as the server counts them, never more")
    func limit() {
        #expect(HeardFrom(.other, detail: String(repeating: "é", count: 90)).detail?.unicodeScalars.count == 80)
        // « é » written as e + accent: two characters for the server, one on screen.
        let decomposed = String(repeating: "e\u{0301}", count: 50)
        let kept = HeardFrom(.other, detail: decomposed).detail
        #expect(kept?.unicodeScalars.count == 80)
        #expect(HeardFrom.clamped(decomposed).unicodeScalars.count == 80)
    }
}
