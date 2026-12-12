import Foundation
import SouffleCore

/// Réglages non secrets, dans UserDefaults.
enum Preferences {
    /// Touche maintenue pour dicter ; fn par défaut. Lue à chaque événement par le moniteur : un changement
    /// s'applique sans relance.
    static var dictationKey: DictationKey {
        get { DictationKey(storedValue: UserDefaults.standard.string(forKey: "dictationKey")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "dictationKey") }
    }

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

    /// Laisser le texte dicté dans le presse-papier après le collage, pour le recoller ailleurs.
    /// Sans cette option, le presse-papier d'avant la dictée est restauré.
    static var keepsDictationInClipboard: Bool {
        get { UserDefaults.standard.object(forKey: "keepsDictationInClipboard") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "keepsDictationInClipboard") }
    }

    /// Dictionnaire personnel : mots à écrire exactement (noms propres, jargon). Reste sur ce Mac.
    static var dictionary: [String] {
        get { UserDefaults.standard.stringArray(forKey: "dictionary") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "dictionary") }
    }

    /// Snippets : déclencheur dit → texte collé. Restent sur ce Mac.
    static var snippets: [Snippet] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "snippets") else { return [] }
            return (try? JSONDecoder().decode([Snippet].self, from: data)) ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "snippets") }
    }

    /// Ton choisi pour une famille d'apps (onglet Style).
    static func tone(for style: AppStyle) -> Tone {
        UserDefaults.standard.string(forKey: "tone.\(style.rawValue)").flatMap(Tone.init(rawValue:)) ?? style.defaultTone
    }

    static func setTone(_ tone: Tone, for style: AppStyle) {
        UserDefaults.standard.set(tone.rawValue, forKey: "tone.\(style.rawValue)")
    }

    /// Correction en direct : désactivée par défaut. Désactivée, rien n'est créé : ni moniteur, ni tap, ni requête.
    static var liveCorrectionEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "liveCorrectionEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "liveCorrectionEnabled") }
    }

    /// Comment la correction en direct intervient, partout (« Discrète » par défaut). Lu au lancement ; un mode par
    /// app viendra avec l'onglet « Correction ».
    static var liveCorrectionMode: CorrectionMode {
        get { CorrectionMode(storedValue: UserDefaults.standard.string(forKey: "liveCorrectionMode")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "liveCorrectionMode") }
    }

    /// Tab n'est plus jamais capté : tap abandonné après une désactivation par macOS, ou coupé depuis le menu.
    /// Seule la touche de correction (`CorrectionGesture`) accepte alors une correction.
    static var liveCorrectionKeyTapDisabled: Bool {
        get { UserDefaults.standard.bool(forKey: "liveCorrectionKeyTapDisabled") }
        set { UserDefaults.standard.set(newValue, forKey: "liveCorrectionKeyTapDisabled") }
    }

    static var formattingModel: FormattingModel {
        get { FormattingModel(storedValue: UserDefaults.standard.string(forKey: "formattingModel")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "formattingModel") }
    }
}
