import Foundation
import SouffleCore

/// Réglages non secrets, dans UserDefaults.
enum Preferences {
    /// Code langue ISO, ou chaîne vide pour la détection automatique.
    static var languageCode: String {
        get { UserDefaults.standard.string(forKey: "languageCode") ?? "fr" }
        set { UserDefaults.standard.set(newValue, forKey: "languageCode") }
    }

    static var formattingModel: FormattingModel {
        get { FormattingModel(storedValue: UserDefaults.standard.string(forKey: "formattingModel")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "formattingModel") }
    }
}
