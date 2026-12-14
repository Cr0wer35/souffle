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
    private static let selectionBudget: Duration = .milliseconds(250)
    private static let selectionPollInterval: Duration = .milliseconds(10)

    /// `isCancelled` devient vrai dès que l'utilisateur tape : rien n'est collé après. Après la lecture, aucune
    /// sélection n'est écrite et rien n'est collé si le focus a quitté le champ lu (`ApplyCancelRule.cancelsWrite`) :
    /// l'application se termine alors en `cancelled`.
    static func apply(_ edit: TextEdit, expected: TextBlock, cursorAfter: Int,
                      isCancelled: @escaping @Sendable () -> Bool) async -> LiveCorrectionMachine.ApplyOutcome {
        guard let field = await FocusedTextReader.readEditableField(), expected.isUnchanged(in: field.snapshot) else {
            return .stale
        }
        let start = expected.utf16Range.lowerBound
        let original = (expected.text as NSString).substring(with: NSRange(
            location: edit.utf16Range.lowerBound - start, length: edit.utf16Range.count))
        // Modificateurs relâchés et presse-papier prêt avant de sélectionner : entre la sélection et Cmd+V, une
        // touche tapée remplacerait la plage, cette fenêtre doit être la plus courte possible.
        await PasteInserter.waitForModifiersReleased()
        let positions = await offMain { field.read.positions(in: expected) }
        if isCancelled() { return .cancelled }
        guard ApplyCancelRule.canAim(in: expected, positions: positions) else { return .refused }
        let paste = PasteInserter.prepare(edit.replacement, keepingInClipboard: false)
        switch await select(edit.utf16Range, holding: original, in: field, isCancelled: isCancelled) {
        case .focusMoved:
            PasteInserter.discard(paste)
            Log.liveCorrection.notice("correction not applied: focus moved")
            return .cancelled
        case .cancelled:
            PasteInserter.discard(paste)
            return .cancelled
        case .refused:
            PasteInserter.discard(paste)
            // Une touche tapée pendant l'attente : seule la sélection demandée est défaite, jamais le curseur déplacé.
            if isCancelled() {
                return await cancelSelection(of: edit, in: field)
            }
            // L'app refuse la sélection : le curseur d'avant revient, la ligne corrigée ira au presse-papier.
            await putBackCursor(in: field, isCancelled: isCancelled)
            return .refused
        case .selected:
            break
        }
        // Juste avant Cmd+V : le focus doit être sur le champ lu, ni mot de passe ni saisie sécurisée (un Tab a pu
        // l'emmener ailleurs). Lu hors du thread principal : la garde ne fait plus qu'un appel sans attente.
        let focus = await knownFocus(of: field)
        guard PasteInserter.paste(paste, if: { focus == .onReadField && !isCancelled() }) else {
            return await cancelSelection(of: edit, in: field)
        }
        return await restoreCursor(cursorAfter, after: edit, original: original, in: field)
    }

    /// Le curseur ne revient qu'une fois le collage visible dans le champ, même si une touche a annulé entre-temps :
    /// la sélection a été posée et Cmd+V est parti, sans cette remise la touche suivante tomberait au milieu du
    /// paragraphe. Ce qui a été tapé juste après le collage décale le curseur d'autant (`ApplyCancelRule.restoreStep`).
    /// Focus parti : rien n'est écrit, `cancelledWithoutTab`. Focus sans réponse : on attend le relevé suivant. Curseur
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
            return reason == .focusMoved ? .cancelledWithoutTab : .applied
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
                guard let now = field.readAgain() else { return .wait }
                let step = rule(now.text, now.selection, field.focus())
                if case .put(let caret) = step { now.select(caret..<caret) }
                return step
            }
            guard step == .wait else { return step }
            try? await Task.sleep(for: pastePollInterval)
        }
        return nil
    }

    /// Annulée après la sélection : la plage ne doit pas rester sélectionnée sous la touche suivante. Si l'utilisateur
    /// l'a déjà remplacée, ou si le focus a quitté le champ, on ne touche plus à rien. Si l'app ne répond pas, les mots
    /// sont peut-être encore sélectionnés : le Tab avalé n'est pas rendu, il les remplacerait.
    private static func cancelSelection(of edit: TextEdit, in field: EditableField) async -> LiveCorrectionMachine.ApplyOutcome {
        switch await knownFocus(of: field) {
        case .elsewhere: return .cancelled
        case .unknown: return .cancelledWithoutTab
        case .onReadField: break
        }
        guard let now = await readAgain(field) else { return .cancelledWithoutTab }
        return await offMain {
            guard let selection = now.selection else { return .cancelledWithoutTab }
            guard let caret = edit.caretAfterCancel(selectionNow: selection, cursorBefore: field.snapshot.cursorUTF16,
                                                    lengthBefore: field.length, lengthNow: now.text.utf16.count) else { return .cancelled }
            return now.select(caret..<caret) ? .cancelled : .cancelledWithoutTab
        }
    }

    /// Le champ, relu tant que l'app ne répond pas ou que la page se refait, dans la limite du budget : la touche tapée
    /// est justement ce qui l'occupe.
    private static func readAgain(_ field: EditableField) async -> FieldReading? {
        let deadline = ContinuousClock.now + selectionBudget
        while true {
            let now = await offMain { field.readAgain() }
            guard now?.selection == nil, ContinuousClock.now < deadline else { return now }
            try? await Task.sleep(for: selectionPollInterval)
        }
    }

    /// Le focus, redemandé tant que l'app ne répond pas, dans la limite du budget.
    private static func knownFocus(of field: EditableField) async -> ApplyCancelRule.Focus {
        let deadline = ContinuousClock.now + selectionBudget
        while true {
            let focus = await offMain { field.focus() }
            guard focus == .unknown, ContinuousClock.now < deadline else { return focus }
            try? await Task.sleep(for: selectionPollInterval)
        }
    }

    private enum Selection: Sendable {
        case selected, refused, focusMoved, cancelled
    }

    /// Sélectionne les mots à remplacer, eux seuls, si le focus est encore sur le champ lu, et attend de les voir en
    /// place. Une touche tapée n'interrompt pas l'attente : posée après elle, dans le budget, la sélection est défaite.
    private static func select(_ range: Range<Int>, holding original: String, in field: EditableField,
                               isCancelled: @escaping @Sendable () -> Bool) async -> Selection {
        let asked = await offMain { () -> Selection in
            guard !field.focusMovedAway() else { return .focusMoved }
            guard !isCancelled() else { return .cancelled }
            return field.read.select(range) ? .selected : .refused
        }
        guard asked == .selected else { return asked }
        let deadline = ContinuousClock.now + selectionBudget
        repeat {
            let isPlaced = await offMain {
                guard let now = field.readAgain() else { return false }
                return ApplyCancelRule.selectionIsPlaced(wanted: range, original: original, selection: now.selection,
                                                         selectedText: now.selectedText, isWeb: now.isWeb)
            }
            if isPlaced { return .selected }
            try? await Task.sleep(for: selectionPollInterval)
        } while ContinuousClock.now < deadline
        Log.liveCorrection.notice("correction selection not in place in time")
        return .refused
    }

    private static func putBackCursor(in field: EditableField, isCancelled: @escaping @Sendable () -> Bool) async {
        await offMain {
            guard !field.focusMovedAway(), !isCancelled() else { return }
            field.read.select(field.snapshot.cursorUTF16..<field.snapshot.cursorUTF16)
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
