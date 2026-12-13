import Testing
@testable import SouffleCore

@Suite("TextBlock")
struct TextBlockTests {
    private func field(_ text: String, cursor: Int, start: Int = 0, clippedBefore: Bool = false,
                       clippedAfter: Bool = false) -> FieldSnapshot {
        FieldSnapshot(bundleID: "com.apple.notes", fieldID: 1, text: text, textStartUTF16: start,
                      isClippedBefore: clippedBefore, isClippedAfter: clippedAfter, cursorUTF16: cursor)
    }

    @Test("The line of the cursor, delimited by line breaks")
    func line() {
        let text = "Premier paragraphe ici présent.\n\nLe deuxième est celui-ci avec le curseur.\n\nTroisième."
        let block = TextBlock.around(field(text, cursor: 50))
        #expect(block?.text == "Le deuxième est celui-ci avec le curseur.")
        #expect(block?.utf16Range == 33..<74)
    }

    @Test("Every line break ends the line, alone or not", arguments: ["\n", "\r\n", "\r", "\u{2028}", "\u{2029}"])
    func lineBreaks(separator: String) {
        let title = "Le titre de la note", body = "une phrase qui suit le titre"
        let text = title + separator + body + separator + "et la fin de la note"
        let bodyStart = (title + separator).utf16.count
        for cursor in [bodyStart, bodyStart + 5, bodyStart + body.utf16.count] {
            let block = TextBlock.around(field(text, cursor: cursor))
            #expect(block?.text == body)
            #expect(block?.utf16Range == bodyStart..<(bodyStart + body.utf16.count))
        }
        #expect(TextBlock.around(field(text, cursor: title.utf16.count))?.text == title)
    }

    @Test("Just after Return, the new line is empty: nothing to send")
    func emptyLine() {
        let text = "Une ligne avec des mots\n"
        #expect(TextBlock.around(field(text, cursor: text.utf16.count)) == nil)
    }

    @Test("Ranges are absolute in the field when the window does not start at 0")
    func windowOffset() {
        let window = "fin.\n\nUn paragraphe de plusieurs mots ici"
        let block = TextBlock.around(field(window, cursor: 1_000 + 20, start: 1_000, clippedBefore: true))
        #expect(block?.text == "Un paragraphe de plusieurs mots ici")
        #expect(block?.utf16Range == 1_006..<1_041)
    }

    @Test("A line cut by a clipped edge of the window is not sent")
    func clippedEdges() {
        let text = "début coupé du paragraphe en cours de frappe"
        #expect(TextBlock.around(field(text, cursor: 1_010, start: 1_000, clippedBefore: true)) == nil)
        #expect(TextBlock.around(field(text, cursor: 10, clippedAfter: true)) == nil)
        #expect(TextBlock.around(field(text, cursor: 10)) != nil)
    }

    @Test("Too short, too long, or without letters: nothing to send")
    func limits() {
        #expect(TextBlock.around(field("deux mots", cursor: 5)) == nil)
        #expect(TextBlock.around(field("acheter du pian", cursor: 5)) != nil)
        #expect(TextBlock.around(field("4970 1012 3456 7890", cursor: 5)) == nil)
        let long = Array(repeating: "mot", count: 201).joined(separator: " ")
        #expect(TextBlock.around(field(long, cursor: 5)) == nil)
    }

    @Test("Cursor outside the window gives nothing")
    func cursorOutside() {
        #expect(TextBlock.around(field("un deux trois quatre cinq", cursor: 500)) == nil)
    }

    @Test("Offsets are UTF-16: emoji and accents before the line")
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
