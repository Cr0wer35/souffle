/// Les onglets des Réglages : un par module de Souffle, puis ce qui vaut pour tous.
enum SettingsSection: CaseIterable, PageSection {
    case dictation, correction, meetings, account, advanced

    /// Compte seulement quand Souffle a un serveur. Seule source pour la page et la recherche, jamais `allCases`.
    static func available(account: Bool) -> [SettingsSection] {
        allCases.filter { $0 != .account || account }
    }

    var title: String {
        switch self {
        case .dictation: "Dictée"
        case .correction: "Correction"
        case .meetings: "Réunions"
        case .account: "Compte"
        case .advanced: "Avancé"
        }
    }

    var icon: SouffleAnimation {
        switch self {
        case .dictation: .iconDictation
        case .correction: .iconCorrection
        case .meetings: .iconMeetings
        case .account: .iconAccount
        case .advanced: .iconKey
        }
    }

    /// Ce que la recherche (⌘K) trouve aussi dans cet onglet.
    var keywords: [String] {
        switch self {
        case .dictation: ["touche", "fn", "langue", "son", "muet", "musique", "presse-papier", "mise en forme", "écriture", "rapide", "soignée"]
        case .correction: ["correction en direct", "orthographe", "fautes", "souligné"]
        case .meetings: ["notes", "compte rendu", "Meet", "Zoom", "Teams", "son du Mac"]
        case .account: ["e-mail", "connexion", "essai", "abonnement"]
        case .advanced: ["clés", "API", "ElevenLabs", "Anthropic", "permissions", "Accessibilité", "démarrage", "ouverture", "allumage", "version"]
        }
    }
}
