import CoreGraphics
import Testing
@testable import SouffleCore

@Suite("CorrectionSpan")
struct CorrectionSpanTests {
    private func suggestion(_ typed: String, _ fixed: String, described: [CorrectionReply.Change] = [],
                            at start: Int = 1_000) -> LiveCorrectionMachine.Suggestion {
        LiveCorrectionMachine.Suggestion(
            token: 1, block: TextBlock(text: typed, utf16Range: start..<(start + typed.utf16.count)), corrected: fixed,
            diff: CorrectionDiff(original: typed, corrected: fixed), cursorUTF16: start + typed.utf16.count,
            described: described
        )
    }

    @Test("One span per change, absolute in the field, with the words as typed and as corrected")
    func spans() {
        let spans = CorrectionSpan.spans(of: suggestion("Je lui envoi la lettre.", "Je lui envoie la lettre."))
        #expect(spans == [CorrectionSpan(range: 1_007..<1_012, from: "envoi", to: "envoie", category: nil)])
    }

    @Test("The category comes from the model's change with the same words")
    func category() {
        let described = [CorrectionReply.Change(from: "la", to: "là", category: "homophone"),
                         CorrectionReply.Change(from: "bossé", to: "bosser", category: "conjugaison")]
        let spans = CorrectionSpan.spans(of: suggestion("Bon ben la je dois bossé.", "Bon ben là je dois bosser.", described: described))
        #expect(spans.map(\.category) == ["homophone", "conjugaison"])
        #expect(spans.map(\.range) == [1_008..<1_010, 1_019..<1_024])
    }

    @Test("A model change that spans more words than the diff still gives its category")
    func widerModelChange() {
        let described = [CorrectionReply.Change(from: "rouge tu", to: "rouge, tu", category: "typographie")]
        let spans = CorrectionSpan.spans(of: suggestion("Une voiture rouge tu crois", "Une voiture rouge, tu crois", described: described))
        #expect(spans.count == 1)
        #expect(spans.first?.category == "typographie")
    }

    @Test("A short word never borrows the category of a longer one that contains it")
    func wholeWords() {
        let described = [CorrectionReply.Change(from: "la", to: "là", category: "homophone")]
        let spans = CorrectionSpan.spans(of: suggestion("Il a mangé", "Il à mangé", described: described))
        #expect(spans.map(\.category) == [nil])
    }

    @Test("An insertion is shown on the word before it: « penses » → « penses que »")
    func insertion() {
        let spans = CorrectionSpan.spans(of: suggestion("tu penses je peux", "tu penses que je peux"))
        #expect(spans == [CorrectionSpan(range: 1_003..<1_009, from: "penses", to: "penses que", category: nil)])
    }

    @Test("An insertion with no word before it is not underlined (Tab still applies it)")
    func insertionAtStart() {
        #expect(CorrectionSpan.spans(of: suggestion("bonjour à tous", "Alors bonjour à tous")).isEmpty)
    }

    @Test("Hit test: the span under the mouse, with a little slack around the underline")
    func hit() {
        let rects: [CGRect?] = [CGRect(x: 10, y: 100, width: 40, height: 16), nil, CGRect(x: 80, y: 100, width: 30, height: 16)]
        #expect(CorrectionSpan.index(at: CGPoint(x: 20, y: 108), in: rects) == 0)
        #expect(CorrectionSpan.index(at: CGPoint(x: 95, y: 118), in: rects) == 2)
        #expect(CorrectionSpan.index(at: CGPoint(x: 60, y: 108), in: rects) == nil)
    }

    @Test("Underline rectangle: one line only, never a guess", arguments: [
        // (span, first character, expected)
        (CGRect(x: 10, y: 100, width: 40, height: 17), CGRect(x: 10, y: 100, width: 8, height: 17),
         CGRect(x: 10, y: 100, width: 40, height: 17)),
        // Le mot passe à la ligne : le rectangle couvre deux lignes, rien n'est dessiné.
        (CGRect(x: 0, y: 100, width: 300, height: 36), CGRect(x: 260, y: 100, width: 8, height: 17), nil),
        // L'app rend un rectangle vide ou hors de toute ligne.
        (CGRect(x: 10, y: 100, width: 0, height: 17), CGRect(x: 10, y: 100, width: 8, height: 17), nil),
        (CGRect(x: 10, y: 100, width: 40, height: 17), CGRect(x: 90, y: 300, width: 8, height: 17), nil),
    ] as [(CGRect, CGRect, CGRect?)])
    func underlineRect(span: CGRect, first: CGRect, expected: CGRect?) {
        #expect(CorrectionSpan.underlineRect(span: span, firstCharacter: first) == expected)
    }

    @Test("Underline rectangle: nothing when AX gave nothing")
    func underlineRectMissing() {
        #expect(CorrectionSpan.underlineRect(span: nil, firstCharacter: CGRect(x: 0, y: 0, width: 8, height: 17)) == nil)
        #expect(CorrectionSpan.underlineRect(span: CGRect(x: 0, y: 0, width: 8, height: 17), firstCharacter: nil) == nil)
    }

    @Test("Accessibility rectangles (top-left origin) become screen rectangles (bottom-left origin)")
    func screenRect() {
        let ax = CGRect(x: 100, y: 200, width: 40, height: 17)
        #expect(CorrectionSpan.screenRect(fromAccessibility: ax, primaryScreenHeight: 1_000) == CGRect(x: 100, y: 783, width: 40, height: 17))
    }
}
