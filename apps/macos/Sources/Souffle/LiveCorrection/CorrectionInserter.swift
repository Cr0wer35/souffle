import Foundation
import SouffleCore

/// Applique une correction acceptée : seulement la partie changée, jamais tout le paragraphe.
/// Relit le champ, vérifie que le paragraphe n'a pas bougé, sélectionne la plage changée par l'accessibilité,
/// colle le remplacement (presse-papier temporaire, celui d'avant restauré), puis remet le curseur où il était.
@MainActor
enum CorrectionInserter {
    /// Le collage arrive dans l'app de façon asynchrone : on attend de le voir avant de déplacer le curseur.
    private static let pastePolls = 25
    private static let pastePollInterval: Duration = .milliseconds(20)
    /// Un navigateur pose la sélection en retard ; au-delà, l'app l'a refusée.
    private static let selectionPolls = 20
    private static let selectionPollInterval: Duration = .milliseconds(10)

    /// `isCancelled` devient vrai dès que l'utilisateur tape : rien n'est collé après. Après la lecture, aucune
    /// sélection n'est écrite et rien n'est collé si le focus a quitté le champ lu (`ApplyCancelRule.cancelsWrite`) :
    /// l'application se termine alors en `cancelled`.
    static func apply(_ edit: TextEdit, expected: TextBlock, cursorAfter: Int,
                      isCancelled: @Sendable () -> Bool) async -> LiveCorrectionMachine.ApplyOutcome {
        guard let field = await FocusedTextReader.readEditableField(), expected.isUnchanged(in: field.snapshot) else {
            return .stale
        }
        let start = expected.utf16Range.lowerBound
        let original = (expected.text as NSString).substring(with: NSRange(
            location: edit.utf16Range.lowerBound - start, length: edit.utf16Range.count))
        // Modificateurs relâchés et presse-papier prêt avant de sélectionner : entre la sélection et Cmd+V, une
        // touche tapée remplacerait la plage, cette fenêtre doit être la plus courte possible.
        await PasteInserter.waitForModifiersReleased()
        if isCancelled() { return .cancelled }
        let paste = PasteInserter.prepare(edit.replacement, keepingInClipboard: false)
        switch await select(edit.utf16Range, holding: original, of: expected, in: field) {
        case .focusMoved:
            PasteInserter.discard(paste)
            Log.liveCorrection.notice("correction not applied: focus moved")
            return .cancelled
        case .refused:
            // L'app refuse la sélection : presse-papier et curseur d'avant reviennent, le paragraphe corrigé ira au
            // presse-papier.
            PasteInserter.discard(paste)
            await putBackCursor(in: field)
            return .refused
        case .selected:
            break
        }
        // Juste avant Cmd+V : le focus doit être sur le champ lu, ni mot de passe ni saisie sécurisée (un Tab a pu
        // l'emmener ailleurs). Lu hors du thread principal : la garde ne fait plus qu'un appel sans attente.
        let focusMoved = await offMain { field.focusMovedAway() }
        guard PasteInserter.paste(paste, if: { !focusMoved && !isCancelled() }) else {
            await releaseSelection(of: edit, in: field)
            return .cancelled
        }
        return await restoreCursor(cursorAfter, after: edit, original: original, in: field)
    }

    /// Le curseur ne revient qu'une fois le collage visible dans le champ, même si une touche a annulé entre-temps :
    /// la sélection a été posée et Cmd+V est parti, sans cette remise la touche suivante tomberait au milieu du
    /// paragraphe. Ce qui a été tapé juste après le collage décale le curseur d'autant (`ApplyCancelRule.restoreStep`).
    /// Focus parti : rien n'est écrit, `cancelledAfterPaste`. Focus sans réponse : on attend le relevé suivant. Curseur
    /// déplacé, texte modifié, collage pas vu à temps : il reste où il est.
    private static func restoreCursor(_ cursor: Int, after edit: TextEdit, original: String,
                                      in field: EditableField) async -> LiveCorrectionMachine.ApplyOutcome {
        let step = await pollCaret(in: field) { value, selection, focus in
            ApplyCancelRule.restoreStep(edit, original: original, cursorAfter: cursor, value: value, selection: selection,
                                        fieldLengthBefore: field.length, focus: focus)
        }
        switch step {
        case .put:
            return .applied
        case .leave(let reason):
            log(reason.rawValue)
            return reason == .focusMoved ? .cancelledAfterPaste : .applied
        case .wait, nil:
            log("paste not seen in time")
            return .applied
        }
    }

    /// ⌘Z juste après un collage : une fois l'annulation passée dans l'app, si le paragraphe d'origine est revenu et
    /// que la plage remplacée est sélectionnée, le curseur revient à `cursorBefore` (`ApplyCancelRule.undoStep`).
    /// Seulement dans le champ du collage (`fieldID`), jamais dans un champ mot de passe ni sous saisie sécurisée
    /// (`readEditableField`, puis le focus à chaque relevé). Vrai si le curseur a été remis.
    static func restoreCaretAfterUndo(_ edit: TextEdit, expected: TextBlock, cursorBefore: Int, fieldID: Int) async -> Bool {
        guard let field = await FocusedTextReader.readEditableField(), field.snapshot.fieldID == fieldID else { return false }
        let step = await pollCaret(in: field) { value, selection, focus in
            ApplyCancelRule.undoStep(edit, expected: expected, cursorBefore: cursorBefore, value: value, selection: selection,
                                     focus: focus)
        }
        if case .put = step { return true }
        return false
    }

    /// Relève le champ jusqu'à `pastePolls` fois, tant que `rule` dit d'attendre ; le curseur est écrit dans le même
    /// passage hors du thread principal que le relevé (le moins d'écart possible), seulement si `rule` l'a dit avec le
    /// focus connu sur ce champ. nil : toujours en attente à la fin du budget.
    private static func pollCaret(
        in field: EditableField,
        rule: @escaping @Sendable (_ value: String, _ selection: Range<Int>?,
                                   _ focus: ApplyCancelRule.Focus) -> ApplyCancelRule.RestoreStep
    ) async -> ApplyCancelRule.RestoreStep? {
        for _ in 0..<pastePolls {
            let step = await offMain { () -> ApplyCancelRule.RestoreStep in
                // L'app ne répond pas : on attend le relevé suivant.
                guard let value = field.value() else { return .wait }
                let step = rule(value, field.selection(), field.focus())
                if case .put(let caret) = step { field.select(caret..<caret) }
                return step
            }
            guard step == .wait else { return step }
            try? await Task.sleep(for: pastePollInterval)
        }
        return nil
    }

    /// Annulée après la sélection : la plage ne doit pas rester sélectionnée sous la touche suivante. Si l'utilisateur
    /// l'a déjà remplacée, ou si le focus a quitté le champ, on ne touche plus à rien.
    private static func releaseSelection(of edit: TextEdit, in field: EditableField) async {
        await offMain {
            guard !field.focusMovedAway() else { return }
            let lengthNow = field.value().map { ($0 as NSString).length } ?? field.length
            guard let caret = edit.caretAfterCancel(selectionNow: field.selection(), cursorBefore: field.snapshot.cursorUTF16,
                                                    lengthBefore: field.length, lengthNow: lengthNow) else { return }
            field.select(caret..<caret)
        }
    }

    private enum Selection: Sendable {
        case selected, refused, focusMoved
    }

    /// Sélectionne les mots à remplacer, et vérifie que ce sont eux. Dans une page web, la ligne entière d'abord : un
    /// « a » seul se retrouverait aussi bien à la mauvaise place.
    private static func select(_ range: Range<Int>, holding original: String, of line: TextBlock,
                               in field: EditableField) async -> Selection {
        if await offMain({ field.isWebContent() }) {
            let selection = await select(line.utf16Range, holding: line.text, in: field)
            guard selection == .selected else { return selection }
        }
        return await select(range, holding: original, in: field)
    }

    /// Toute sélection écrite après la lecture : seulement si le focus est encore sur le champ lu.
    private static func select(_ range: Range<Int>, holding text: String, in field: EditableField) async -> Selection {
        let asked = await offMain { () -> Selection in
            guard !field.focusMovedAway() else { return .focusMoved }
            return field.select(range) ? .selected : .refused
        }
        guard asked == .selected else { return asked }
        var step = ApplyCancelRule.SelectionStep.wait
        for _ in 0..<selectionPolls {
            step = await offMain {
                ApplyCancelRule.selectionStep(wanted: range, original: text, selection: field.selection(),
                                              selectedText: field.selectedText())
            }
            guard step == .wait else { break }
            try? await Task.sleep(for: selectionPollInterval)
        }
        guard step != .ready else { return .selected }
        Log.liveCorrection.notice("correction selection refused: \(step.rawValue, privacy: .public)")
        return .refused
    }

    private static func putBackCursor(in field: EditableField) async {
        await offMain {
            guard !field.focusMovedAway() else { return }
            field.select(field.snapshot.cursorUTF16..<field.snapshot.cursorUTF16)
        }
    }

    private static func log(_ reason: String) {
        Log.liveCorrection.notice("correction cursor not restored: \(reason, privacy: .public)")
    }

    /// Un appel AX peut attendre la réponse de l'app (timeout de messagerie) : jamais sur le thread principal.
    private static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated, operation: work).value
    }
}
