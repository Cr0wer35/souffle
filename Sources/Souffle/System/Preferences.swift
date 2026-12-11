import Foundation
import SouffleCore

/// Réglages non secrets, dans UserDefaults.
enum Preferences {
    /// Code langue ISO, ou chaîne vide pour la détection automatique.
    static var languageCode: String {
        get { UserDefaults.standard.string(forKey: "languageCode") ?? "fr" }
        set { UserDefaults.standard.set(newValue, forKey: "languageCode") }
    }

    /// Mise en forme par Claude. Sans elle, le texte collé est la transcription, commandes vocales appliquées.
    static var formatsWithClaude: Bool {
        get { UserDefaults.standard.object(forKey: "formatsWithClaude") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "formatsWithClaude") }
    }

    /// Dictionnaire personnel : mots à écrire exactement (noms propres, jargon). Reste sur ce Mac.
    static var dictionary: [String] {
        get { UserDefaults.standard.stringArray(forKey: "dictionary") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "dictionary") }
    }

    static var formattingModel: FormattingModel {
        get { FormattingModel(storedValue: UserDefaults.standard.string(forKey: "formattingModel")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "formattingModel") }
    }
}
