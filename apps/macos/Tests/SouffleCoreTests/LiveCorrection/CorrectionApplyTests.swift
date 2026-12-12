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

    /// La remise du curseur après Cmd+V, sur « bossé » → « bosser », curseur d'avant en fin de paragraphe (40 → 41).
    private static let before = "Je suis en train de bossé sur le projet."
    private static let edit = TextEdit(utf16Range: 20..<25, replacement: "bosser")

    private func step(_ value: String, _ selection: Range<Int>?, cursorAfter: Int = 41,
                      focus: ApplyCancelRule.Focus = .onReadField,
                      edit: TextEdit = Self.edit, original: String = "bossé",
                      lengthBefore: Int = 40) -> ApplyCancelRule.RestoreStep {
        ApplyCancelRule.restoreStep(edit, original: original, cursorAfter: cursorAfter, value: value,
                                    selection: selection, fieldLengthBefore: lengthBefore, focus: focus)
    }

    @Test("Before the paste reaches the field: wait; once there with the caret behind it: put the cursor back")
    func applied() {
        #expect(step(Self.before, 20..<25) == .wait)
        #expect(step("Je suis en train de bosser sur le projet.", 26..<26) == .put(41))
        // L'app ne répond pas sur la sélection : on attend.
        #expect(step("Je suis en train de bosser sur le projet.", nil) == .wait)
    }

    @Test("A same-length or shortening replacement is not mistaken for done before the paste")
    func notYetApplied() {
        let accent = TextEdit(utf16Range: 8..<10, replacement: "là")
        #expect(step("Bon ben la je", 8..<10, cursorAfter: 13, edit: accent, original: "la", lengthBefore: 13) == .wait)
        #expect(step("Bon ben là je", 10..<10, cursorAfter: 13, edit: accent, original: "la", lengthBefore: 13) == .put(13))
        // « de de » → « de » : avant le collage, « de » est déjà là ; le texte d'origine encore en place dit d'attendre.
        let removal = TextEdit(utf16Range: 6..<11, replacement: "de")
        #expect(step("train de de bosser", 6..<11, cursorAfter: 15, edit: removal, original: "de de", lengthBefore: 18) == .wait)
        #expect(step("train de bosser", 8..<8, cursorAfter: 15, edit: removal, original: "de de", lengthBefore: 18) == .put(15))
    }

    @Test("Keys typed right after the paste: the cursor still goes back, shifted by what they wrote")
    func typedAfterPaste() {
        let typed = "Je suis en train de bosserx sur le projet."
        #expect(step(typed, 27..<27) == .put(42))
        // Le curseur d'avant était avant la plage : il ne bouge pas.
        #expect(step(typed, 27..<27, cursorAfter: 3) == .put(3))
    }

    @Test("The caret already moved in the field (a click): it is not put back, with or without text typed")
    func caretMoved() {
        #expect(step("Je suis en train de bosser sur le projet.", 5..<5) == .leave(.caretMoved))
        #expect(step("Je suis en train de bosserx sur le projet.", 40..<40) == .leave(.caretMoved))
    }

    @Test("A Backspace right after the paste: nothing is written, and the reason says so")
    func editedAfterPaste() {
        #expect(step("Je suis en train de bosse sur le projet.", 25..<25) == .leave(.edited))
        #expect(ApplyCancelRule.RestoreStep.Leave.edited.rawValue == "edited after paste")
    }

    @Test("Focus left the field read (Tab, click, password field): nothing is written, whatever the field shows")
    func focusMoved() {
        #expect(step("Je suis en train de bosser sur le projet.", 26..<26, focus: .elsewhere) == .leave(.focusMoved))
        #expect(step(Self.before, 20..<25, focus: .elsewhere) == .leave(.focusMoved))
    }

    @Test("The focus query got no answer (the app busy with the paste): wait, nothing written, the caret not given up")
    func focusUnknown() {
        #expect(step("Je suis en train de bosser sur le projet.", 26..<26, focus: .unknown) == .wait)
        #expect(step(Self.before, 20..<25, focus: .unknown) == .wait)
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

    /// ⌘Z après une acceptation (essai en direct du 2026-12-12 dans Notes) : l'app rend « bossé » et le laisse
    /// sélectionné ; le curseur d'avant l'acceptation était en fin de phrase (40).
    private static let block = TextBlock(text: before, utf16Range: 0..<40)

    private func undo(_ value: String, _ selection: Range<Int>?,
                      focus: ApplyCancelRule.Focus = .onReadField) -> ApplyCancelRule.RestoreStep {
        ApplyCancelRule.undoStep(Self.edit, expected: Self.block, cursorBefore: 40, value: value, selection: selection,
                                 focus: focus)
    }

    @Test("⌘Z after an accept: wait while the correction is still there; the original back and selected → caret back")
    func undoRestoresCaret() {
        #expect(undo("Je suis en train de bosser sur le projet.", 41..<41) == .wait)
        #expect(undo(Self.before, 20..<25) == .put(40))
        // L'app ne répond pas sur la sélection : on attend.
        #expect(undo(Self.before, nil) == .wait)
    }

    @Test("⌘Z after an accept: anything but the original span selected over the original text → the field is left alone")
    func undoLeavesFieldAlone() {
        // L'app a rendu le texte sans le sélectionner, ou l'utilisateur a déjà bougé le curseur.
        #expect(undo(Self.before, 25..<25) == .leave(.caretMoved))
        #expect(undo(Self.before, 20..<26) == .leave(.caretMoved))
        // Une touche a déjà remplacé la sélection.
        #expect(undo("Je suis en train de x sur le projet.", 21..<21) == .leave(.edited))
        // Le reste du paragraphe a changé : ce n'est plus le texte d'origine.
        #expect(undo("Tu es en train de bossé sur le projet.", 18..<23) == .leave(.edited))
        #expect(undo(Self.before, 20..<25, focus: .elsewhere) == .leave(.focusMoved))
        // Pas de réponse sur le focus : on attend le relevé suivant.
        #expect(undo(Self.before, 20..<25, focus: .unknown) == .wait)
    }
}
