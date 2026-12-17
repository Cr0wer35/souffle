import AppKit
import SouffleCore

/// Raccourcis de macOS qui partent avec la touche de dictée. Souffle ne peut pas les bloquer (il n'intercepte
/// pas le clavier) : il les détecte et renvoie vers le bon réglage.
enum MacKeyboardConflicts {
    /// Un appui sur fn/Globe déclenche aussi une action macOS (emoji et symboles, source de saisie, dictée).
    /// Clé absente = réglage jamais modifié = action par défaut de macOS ; seul « Ne rien faire » écrit 0.
    static var globeKeyHasAction: Bool {
        let usage = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int
        return usage != 0
    }

    /// La Dictée de macOS est activée et son raccourci est un double appui sur la touche de dictée : elle démarrerait
    /// avec le mode mains libres.
    static func macDictationStarts(with key: DictationKey) -> Bool {
        guard UserDefaults(suiteName: "com.apple.assistant.support")?.bool(forKey: "Dictation Enabled") ?? false else { return false }
        let shortcuts = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        return MacDictationShortcut(entry: shortcuts?[MacDictationShortcut.entryName] as? [String: Any]).starts(with: key)
    }

    /// Réglages Système › Clavier, où se trouvent « Appuyer sur la touche 🌐 » et le raccourci de la Dictée.
    static func openKeyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
    }
}
