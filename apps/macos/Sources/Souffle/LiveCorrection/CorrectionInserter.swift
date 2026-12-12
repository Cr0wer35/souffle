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

    /// `isCancelled` devient vrai dès que l'utilisateur tape : rien n'est collé après.
    static func apply(_ edit: TextEdit, expected: TextBlock, cursorAfter: Int,
                      isCancelled: @Sendable () -> Bool) async -> LiveCorrectionMachine.ApplyOutcome {
        guard let field = await FocusedTextReader.readEditableField(), expected.isUnchanged(in: field.snapshot) else {
            return .stale
        }
        // Modificateurs relâchés et presse-papier prêt avant de sélectionner : entre la sélection et Cmd+V, une
        // touche tapée remplacerait la plage, cette fenêtre doit être la plus courte possible.
        await PasteInserter.waitForModifiersReleased()
        if isCancelled() { return .cancelled }
        let paste = PasteInserter.prepare(edit.replacement, keepingInClipboard: false)
        guard await offMain({ field.select(edit.utf16Range) }) else {
            // L'app refuse la sélection : presse-papier et curseur d'avant reviennent, le paragraphe corrigé ira au
            // presse-papier.
            PasteInserter.discard(paste)
            _ = await offMain { field.select(field.snapshot.cursorUTF16..<field.snapshot.cursorUTF16) }
            return .refused
        }
        // Juste avant Cmd+V : le focus doit être sur le champ lu, ni mot de passe ni saisie sécurisée (un Tab a pu
        // l'emmener ailleurs). Lu hors du thread principal : la garde ne fait plus qu'un appel sans attente.
        let focusMoved = await offMain { field.focusMovedAway() }
        guard PasteInserter.paste(paste, if: { !focusMoved && !isCancelled() }) else {
            await releaseSelection(of: edit, in: field)
            return .cancelled
        }
        await restoreCursor(cursorAfter, after: edit, in: field)
        return .applied
    }

    /// Le curseur ne revient qu'une fois le collage visible dans le champ, même si une touche a annulé entre-temps :
    /// la sélection a été posée et Cmd+V est parti, sans cette remise la touche suivante tomberait au milieu du
    /// paragraphe. Ce qui a été tapé juste après le collage décale le curseur d'autant. Si le collage n'est pas vu,
    /// il reste en fin de remplacement, là où le collage le laisse.
    private static func restoreCursor(_ cursor: Int, after edit: TextEdit, in field: EditableField) async {
        for _ in 0..<pastePolls {
            let restored = await offMain {
                field.value().flatMap { edit.cursorAfterPaste(cursor, in: $0, selection: field.selection(),
                                                              fieldLengthBefore: field.length) }
            }
            if let restored {
                _ = await offMain { field.select(restored..<restored) }
                return
            }
            try? await Task.sleep(for: pastePollInterval)
        }
        Log.liveCorrection.notice("correction cursor not restored: paste not seen in the field")
    }

    /// Annulée après la sélection : la plage ne doit pas rester sélectionnée sous la touche suivante. Si l'utilisateur
    /// l'a déjà remplacée, on ne touche plus à rien.
    private static func releaseSelection(of edit: TextEdit, in field: EditableField) async {
        await offMain {
            let lengthNow = field.value().map { ($0 as NSString).length } ?? field.length
            guard let caret = edit.caretAfterCancel(selectionNow: field.selection(), cursorBefore: field.snapshot.cursorUTF16,
                                                    lengthBefore: field.length, lengthNow: lengthNow) else { return }
            _ = field.select(caret..<caret)
        }
    }

    /// Un appel AX peut attendre la réponse de l'app (timeout de messagerie) : jamais sur le thread principal.
    private static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated, operation: work).value
    }
}
