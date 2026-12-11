import Foundation

/// Réglages non secrets, dans UserDefaults.
enum Preferences {
    /// Code langue ISO, ou chaîne vide pour la détection automatique.
    static var languageCode: String {
        get { UserDefaults.standard.string(forKey: "languageCode") ?? "fr" }
        set { UserDefaults.standard.set(newValue, forKey: "languageCode") }
    }

    static var formattingModel: String {
        get { UserDefaults.standard.string(forKey: "formattingModel") ?? "claude-opus-5-5" }
        set { UserDefaults.standard.set(newValue, forKey: "formattingModel") }
    }
}
