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

    /// « Votre essai est fini » a été montré sur ce Mac.
    static var trialEndAnnounced: Bool {
        get { UserDefaults.standard.bool(forKey: "trialEndAnnounced") }
        set { UserDefaults.standard.set(newValue, forKey: "trialEndAnnounced") }
    }

    /// Le son des autres participants ne se capte que depuis macOS 14.4.
    private static var canRecordMacSound: Bool {
        if #available(macOS 14.4, *) { true } else { false }
    }

    /// Prise de notes des réunions (expérimental). Allumée par défaut (17/12) : elle propose de prendre des notes au début
    /// d'un appel ; rien ne s'enregistre et aucune permission n'est demandée sans un clic. Éteinte dans les Réglages, elle le reste.
    static var notetakerEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "notetakerEnabled") as? Bool ?? canRecordMacSound }
        set { UserDefaults.standard.set(newValue, forKey: "notetakerEnabled") }
    }

    static var recordingTabSize: RecordingTabSize {
        get { UserDefaults.standard.string(forKey: "recordingTabSize").flatMap(RecordingTabSize.init(rawValue:)) ?? .small }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "recordingTabSize") }
    }

    /// Combien de temps garder les réunions ; jusqu'à ce que l'utilisateur les supprime par défaut.
    static var meetingRetention: RetentionPolicy {
        get {
            let days = UserDefaults.standard.integer(forKey: "meetingRetentionDays")
            return days > 0 ? RetentionPolicy(days: days) : .keepUntilDeleted
        }
        set { UserDefaults.standard.set(newValue.days ?? 0, forKey: "meetingRetentionDays") }
    }

    /// Le compte rendu des prochaines réunions (`ReportChoice`).
    static var reportStyle: ReportStyle {
        get { UserDefaults.standard.string(forKey: "reportStyle").flatMap(ReportStyle.init(rawValue:)) ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "reportStyle") }
    }

    static var reportInstructions: String {
        get { UserDefaults.standard.string(forKey: "reportInstructions") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "reportInstructions") }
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

    /// Couper le son du Mac (musique, vidéos) pendant que l'on dicte.
    static var mutesWhileDictating: Bool {
        get { UserDefaults.standard.object(forKey: "mutesWhileDictating") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "mutesWhileDictating") }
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

    /// « À découvrir » : un premier texte a été réécrit à la voix. Le fait seul, jamais le texte.
    static var hasRewritten: Bool {
        get { UserDefaults.standard.bool(forKey: "hasRewritten") }
        set { UserDefaults.standard.set(newValue, forKey: "hasRewritten") }
    }

    /// « À découvrir » : fermée avec la croix, ou tout a été essayé. Elle ne revient pas.
    static var discoveriesDismissed: Bool {
        get { UserDefaults.standard.bool(forKey: "discoveriesDismissed") }
        set { UserDefaults.standard.set(newValue, forKey: "discoveriesDismissed") }
    }

    /// Correction en direct : désactivée par défaut. Désactivée, rien n'est créé : ni moniteur, ni tap, ni requête.
    static var liveCorrectionEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "liveCorrectionEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "liveCorrectionEnabled") }
    }

    /// Le mode des apps sans choix propre (« Suggestion » par défaut).
    static var liveCorrectionMode: CorrectionMode {
        get { CorrectionMode(storedValue: UserDefaults.standard.string(forKey: "liveCorrectionMode")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "liveCorrectionMode") }
    }

    /// La touche de correction choisie ; nil : ⌥ droite.
    static var chosenCorrectionGesture: CorrectionGesture? {
        get {
            UserDefaults.standard.data(forKey: "correctionGesture").flatMap { try? JSONDecoder().decode(CorrectionGesture.self, from: $0) }
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "correctionGesture") }
    }

    /// Celle qui sert : jamais la touche de dictée.
    static var correctionGesture: CorrectionGesture {
        .used(chosen: chosenCorrectionGesture, dictationKey: dictationKey)
    }

    /// Ce que la correction corrige en plus des fautes ; rien par défaut.
    static var correctionExtras: CorrectionExtras {
        get { CorrectionExtras(rawValue: UserDefaults.standard.integer(forKey: "correctionExtras")) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "correctionExtras") }
    }

    /// Les consignes de la personne, pour un texte sélectionné seulement ; vides par défaut.
    static var correctionInstructions: String {
        get { UserDefaults.standard.string(forKey: "correctionInstructions") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "correctionInstructions") }
    }

    /// Le choix fait pour chaque app (« Jamais » ou un mode), par identifiant d'app. Une valeur illisible est ignorée.
    static var liveCorrectionAppChoices: [String: AppChoice] {
        get {
            let stored = UserDefaults.standard.dictionary(forKey: "liveCorrectionAppChoices") as? [String: String] ?? [:]
            return stored.compactMapValues(AppChoice.init(storedValue:))
        }
        set { UserDefaults.standard.set(newValue.mapValues(\.storedValue), forKey: "liveCorrectionAppChoices") }
    }

    /// Règles par app tirées des réglages.
    static var liveCorrectionRules: LiveCorrectionAppRules {
        LiveCorrectionAppRules(choices: liveCorrectionAppChoices, defaultMode: liveCorrectionMode)
    }

    /// « Pause pendant 1 heure » : rien n'est lu avant cette date.
    static var liveCorrectionPausedUntil: Date? {
        get { UserDefaults.standard.object(forKey: "liveCorrectionPausedUntil") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "liveCorrectionPausedUntil") }
    }

    /// Les apps où l'on a tapé récemment, la plus récente d'abord, pour y choisir un mode. Identifiant et nom
    /// seulement, jamais ce qui y est tapé.
    static var liveCorrectionRecentApps: [RecentApp] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "liveCorrectionRecentApps") else { return [] }
            let apps = (try? JSONDecoder().decode([RecentApp].self, from: data)) ?? []
            // Une app notée avant d'être interdite ne reste pas dans la liste.
            let rules = LiveCorrectionAppRules()
            return apps.filter { rules.canChoose(for: $0.bundleID) }
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "liveCorrectionRecentApps") }
    }

    /// Apps où Souffle a déjà dit que tout y est ignoré (`CorrectionStepBack`) : il ne le redit pas.
    static var liveCorrectionSteppedBack: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "liveCorrectionSteppedBack") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "liveCorrectionSteppedBack") }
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
