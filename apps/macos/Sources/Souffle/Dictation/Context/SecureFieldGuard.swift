import Foundation

/// Le champ où l'on dicterait est-il sécurisé (mot de passe) ? Une seule règle, utilisée avant d'envoyer
/// l'audio, avant d'ouvrir la porte audio et avant de coller.
enum SecureFieldGuard {
    /// Champ mot de passe au départ, saisie sécurisée maintenant, ou — si la lecture de départ a manqué de
    /// temps — champ sécurisé d'après une nouvelle lecture. Faute de réponse de l'app, on suppose non sécurisé.
    @MainActor
    static func isSecure(_ context: FocusedTextContext) async -> Bool {
        if context.isSecure || PasteInserter.isSecureInputActive { return true }
        guard context.readTimedOut else { return false }
        let recheck = await FocusedTextReader.focusedFieldIsSecure()
        if recheck == nil { Log.dictation.notice("Secure-field recheck timed out: assuming a normal field") }
        return recheck ?? false
    }
}
