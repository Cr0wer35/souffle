import Testing
import SouffleCore

/// Les vérifications de l'acceptation : le paragraphe n'a pas bougé avant de coller, le collage a bien eu lieu
/// avant de remettre le curseur.
@Suite("Applying a correction")
struct CorrectionApplyTests {
    static let paragraph = "Bon ben la je suis en train de bossé."

    private func snapshot(_ text: String, start: Int) -> FieldSnapshot {
        FieldSnapshot(bundleID: "com.apple.notes", fieldID: 7, text: text, textStartUTF16: start, cursorUTF16: start)
    }

    @Test("The paragraph is unchanged when the same text sits at the same place, the window starting anywhere")
    func unchanged() {
        let block = TextBlock(text: Self.paragraph, utf16Range: 1_008..<(1_008 + Self.paragraph.utf16.count))
        #expect(block.isUnchanged(in: snapshot("Avant.\n\n" + Self.paragraph + "\n\nAprès.", start: 1_000)))
        #expect(block.isUnchanged(in: snapshot(Self.paragraph, start: 1_008)))
    }

    @Test("A paragraph edited, moved, or outside the window read is stale")
    func stale() {
        let block = TextBlock(text: Self.paragraph, utf16Range: 1_008..<(1_008 + Self.paragraph.utf16.count))
        #expect(!block.isUnchanged(in: snapshot("Avant.\n\n" + "Bon ben la je suis en train de bosser.", start: 1_000)))
        #expect(!block.isUnchanged(in: snapshot("Avant!!\n\n" + Self.paragraph, start: 1_000)))
        #expect(!block.isUnchanged(in: snapshot("Avant.\n\nBon ben", start: 1_000)))
        #expect(!block.isUnchanged(in: snapshot(Self.paragraph, start: 1_010)))
    }

    @Test("Unchanged compares UTF-16 units: a decomposed accent is not the same text")
    func exactUnits() {
        let block = TextBlock(text: "bossé", utf16Range: 0..<5)
        #expect(!block.isUnchanged(in: snapshot("bosse\u{0301}", start: 0)))
    }

    @Test("A replacement is seen once the field has the new length and the replacement at its place")
    func applied() {
        let before = "Je suis en train de bossé sur le projet."
        let edit = TextEdit(utf16Range: 20..<25, replacement: "bosser")
        #expect(edit.cursorAfterPaste(41, in: before, selection: 20..<25, fieldLengthBefore: before.utf16.count) == nil)
        let after = "Je suis en train de bosser sur le projet."
        #expect(edit.cursorAfterPaste(41, in: after, selection: 26..<26, fieldLengthBefore: before.utf16.count) == 41)
    }

    @Test("A same-length or shortening replacement is not mistaken for done before the paste")
    func notYetApplied() {
        let sameLength = "Bon ben la je"
        let accent = TextEdit(utf16Range: 8..<10, replacement: "là")
        #expect(accent.cursorAfterPaste(13, in: sameLength, selection: 8..<10, fieldLengthBefore: 13) == nil)
        #expect(accent.cursorAfterPaste(13, in: "Bon ben là je", selection: 10..<10, fieldLengthBefore: 13) == 13)
        // « de de » → « de » : avant le collage, « de » est déjà là, suivi de trois unités ; la plage encore
        // sélectionnée dit que rien n'a été collé.
        let doubled = "train de de bosser"
        let removal = TextEdit(utf16Range: 6..<11, replacement: "de")
        #expect(removal.cursorAfterPaste(18, in: doubled, selection: 6..<11, fieldLengthBefore: 18) == nil)
        #expect(removal.cursorAfterPaste(15, in: "train de bosser", selection: 8..<8, fieldLengthBefore: 18) == 15)
    }

    @Test("Keys typed right after the paste: the cursor still goes back, shifted by what they wrote")
    func typedAfterPaste() {
        let before = "Je suis en train de bossé sur le projet."
        let edit = TextEdit(utf16Range: 20..<25, replacement: "bosser")
        // « x » tapé après Cmd+V tombe en fin de remplacement ; le curseur était en fin de paragraphe.
        let typed = "Je suis en train de bosserx sur le projet."
        #expect(edit.cursorAfterPaste(41, in: typed, selection: 27..<27, fieldLengthBefore: 40) == 42)
        // Le curseur d'avant était avant la plage : il ne bouge pas.
        #expect(edit.cursorAfterPaste(3, in: typed, selection: 27..<27, fieldLengthBefore: 40) == 3)
        // Le texte en plus n'est pas juste derrière le collage (curseur ailleurs) : on ne sait pas, on ne touche à rien.
        #expect(edit.cursorAfterPaste(41, in: typed, selection: 40..<40, fieldLengthBefore: 40) == nil)
    }

    @Test("Cancelled after selecting: the span still selected → caret back where it was, shifted if after the span")
    func caretAfterCancel() {
        let edit = TextEdit(utf16Range: 20..<25, replacement: "bosser")
        #expect(edit.caretAfterCancel(selectionNow: 20..<25, cursorBefore: 40, lengthBefore: 41, lengthNow: 41) == 40)
        #expect(edit.caretAfterCancel(selectionNow: 20..<25, cursorBefore: 10, lengthBefore: 41, lengthNow: 41) == 10)
        // Une lettre arrivée ailleurs entre-temps : le curseur d'après la plage suit l'écart de longueur.
        #expect(edit.caretAfterCancel(selectionNow: 20..<25, cursorBefore: 40, lengthBefore: 41, lengthNow: 42) == 41)
    }

    @Test("Cancelled after selecting: the selection moved or was replaced by the user's key → the field is left alone")
    func leaveFieldAlone() {
        let edit = TextEdit(utf16Range: 20..<25, replacement: "bosser")
        #expect(edit.caretAfterCancel(selectionNow: 21..<21, cursorBefore: 40, lengthBefore: 41, lengthNow: 37) == nil)
        #expect(edit.caretAfterCancel(selectionNow: nil, cursorBefore: 40, lengthBefore: 41, lengthNow: 41) == nil)
    }
}
