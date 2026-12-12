import Testing
@testable import SouffleCore

@Suite("TextBlock")
struct TextBlockTests {
    private func field(_ text: String, cursor: Int, start: Int = 0, clippedBefore: Bool = false,
                       clippedAfter: Bool = false) -> FieldSnapshot {
        FieldSnapshot(bundleID: "com.apple.notes", fieldID: 1, text: text, textStartUTF16: start,
                      isClippedBefore: clippedBefore, isClippedAfter: clippedAfter, cursorUTF16: cursor)
    }

    @Test("The paragraph around the cursor, delimited by blank lines")
    func paragraph() {
        let text = "Premier paragraphe ici présent.\n\nLe deuxième est celui-ci avec le curseur.\n\nTroisième."
        let block = TextBlock.around(field(text, cursor: 50))
        #expect(block?.text == "Le deuxième est celui-ci avec le curseur.")
        #expect(block?.utf16Range == 33..<74)
    }

    @Test("A single line break does not split a paragraph")
    func singleNewline() {
        let text = "Une ligne avec des mots\nune autre ligne qui suit"
        #expect(TextBlock.around(field(text, cursor: 3))?.text == text)
    }

    @Test("Ranges are absolute in the field when the window does not start at 0")
    func windowOffset() {
        let window = "fin.\n\nUn paragraphe de plusieurs mots ici"
        let block = TextBlock.around(field(window, cursor: 1_000 + 20, start: 1_000, clippedBefore: true))
        #expect(block?.text == "Un paragraphe de plusieurs mots ici")
        #expect(block?.utf16Range == 1_006..<1_041)
    }

    @Test("A paragraph cut by a clipped edge of the window is not sent")
    func clippedEdges() {
        let text = "début coupé du paragraphe en cours de frappe"
        #expect(TextBlock.around(field(text, cursor: 1_010, start: 1_000, clippedBefore: true)) == nil)
        #expect(TextBlock.around(field(text, cursor: 10, clippedAfter: true)) == nil)
        #expect(TextBlock.around(field(text, cursor: 10)) != nil)
    }

    @Test("Too short, too long, or without letters: nothing to send")
    func limits() {
        #expect(TextBlock.around(field("trois mots seulement", cursor: 5)) == nil)
        #expect(TextBlock.around(field("4970 1012 3456 7890", cursor: 5)) == nil)
        let long = Array(repeating: "mot", count: 201).joined(separator: " ")
        #expect(TextBlock.around(field(long, cursor: 5)) == nil)
    }

    @Test("Cursor outside the window gives nothing")
    func cursorOutside() {
        #expect(TextBlock.around(field("un deux trois quatre cinq", cursor: 500)) == nil)
    }

    @Test("Offsets are UTF-16: emoji and accents before the paragraph")
    func utf16() {
        let text = "Café 😀 ok\n\nIci un texte de cinq mots"
        let block = TextBlock.around(field(text, cursor: 20))
        #expect(block?.utf16Range.lowerBound == 12)
        #expect(block?.text == "Ici un texte de cinq mots")
    }
}

@Suite("FieldSnapshot")
struct FieldSnapshotTests {
    @Test("Sentence end before the cursor, spaces ignored")
    func sentenceEnd() {
        #expect(FieldSnapshot(bundleID: nil, fieldID: nil, text: "Fini. ", cursorUTF16: 6).endsSentenceBeforeCursor)
        #expect(!FieldSnapshot(bundleID: nil, fieldID: nil, text: "Pas fini", cursorUTF16: 8).endsSentenceBeforeCursor)
        #expect(!FieldSnapshot(bundleID: nil, fieldID: nil, text: "Fini. puis", cursorUTF16: 10).endsSentenceBeforeCursor)
    }

    @Test("Cursor at 0 in a non-empty field is unreliable (Electron)")
    func unreliableCursor() {
        #expect(FieldSnapshot(bundleID: nil, fieldID: nil, text: "abc", cursorUTF16: 0).hasUnreliableCursor)
        #expect(!FieldSnapshot(bundleID: nil, fieldID: nil, text: "", cursorUTF16: 0).hasUnreliableCursor)
    }
}
