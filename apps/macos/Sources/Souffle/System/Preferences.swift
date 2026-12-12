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

    /// Prise de notes des réunions (expérimental), allumée dans les Réglages. Éteinte par défaut : rien ne démarre,
    /// rien n'est créé sur disque.
    static var notetakerEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "notetakerEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "notetakerEnabled") }
    }

    /// Combien de temps garder les réunions ; jusqu'à ce que l'utilisateur les supprime par défaut.
    static var meetingRetention: RetentionPolicy {
        get {
            let days = UserDefaults.standard.integer(forKey: "meetingRetentionDays")
            return days > 0 ? RetentionPolicy(days: days) : .keepUntilDeleted
        }
        set { UserDefaults.standard.set(newValue.days ?? 0, forKey: "meetingRetentionDays") }
    }

    /// Ce que les enregistrements ont montré de la permission « son du Mac » (aucune API ne la donne, T2).
    static var systemAudioAccess: SystemAudioAccess {
        get { UserDefaults.standard.string(forKey: "systemAudioAccess").flatMap(SystemAudioAccess.init(rawValue:)) ?? .notAsked }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "systemAudioAccess") }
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

    static var formattingModel: FormattingModel {
        get { FormattingModel(storedValue: UserDefaults.standard.string(forKey: "formattingModel")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "formattingModel") }
    }
}
