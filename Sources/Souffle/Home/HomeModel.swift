import Foundation
import Observation
import SouffleCore

/// État de la fenêtre principale.
@MainActor
@Observable
final class HomeModel {
    enum Tab: CaseIterable {
        case home, settings, privacy

        var title: String {
            switch self {
            case .home: "Accueil"
            case .settings: "Réglages"
            case .privacy: "Confidentialité"
            }
        }

        var symbol: String {
            switch self {
            case .home: "house"
            case .settings: "slider.horizontal.3"
            case .privacy: "lock.shield"
            }
        }
    }

    var tab: Tab = .home
    let history: HistoryStore
    let keys: APIKeysForm
    var languageCode = Preferences.languageCode {
        didSet { Preferences.languageCode = languageCode }
    }
    var formattingModel = Preferences.formattingModel {
        didSet { Preferences.formattingModel = formattingModel }
    }
    var formatsWithClaude = Preferences.formatsWithClaude {
        didSet { Preferences.formatsWithClaude = formatsWithClaude }
    }
    /// Saisie libre du dictionnaire ; la liste enregistrée en est tirée à chaque frappe.
    var dictionaryText = Preferences.dictionary.joined(separator: ", ") {
        didSet { Preferences.dictionary = PersonalDictionary.parse(dictionaryText) }
    }
    /// Ouvre la configuration guidée (permissions, clés, essai).
    @ObservationIgnored var openOnboarding: () -> Void = {}

    init(history: HistoryStore, keys: APIKeysForm) {
        self.history = history
        self.keys = keys
    }

    var stats: DictationStats {
        DictationStats(records: history.records, now: Date())
    }

    /// Les plus récentes d'abord ; 6 tiennent dans la fenêtre sans défilement.
    var recent: [DictationRecord] {
        Array(history.records.suffix(6).reversed())
    }
}
