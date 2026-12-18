import Foundation

/// Badges, aux noms bien de chez nous. Chacun se mesure sur la progression, jamais sur le texte dicté.
public enum Achievement: String, CaseIterable, Codable, Sendable {
    case firstBreath = "first-breath"
    case earlyBird = "early-bird"
    case hundredTimes = "hundred-times"
    case chatterbox = "chatterbox"
    /// La valeur enregistrée garde le premier nom du badge.
    case tourOfApps = "tour-de-france"
    case goldenQuill = "golden-quill"

    public var title: String {
        switch self {
        case .firstBreath: "Premier souffle"
        case .earlyBird: "Lève-tôt"
        case .hundredTimes: "Cent fois sur le métier"
        case .chatterbox: "Moulin à paroles"
        case .tourOfApps: "Tour du Mac"
        case .goldenQuill: "Plume d’or"
        }
    }

    public var detail: String {
        switch self {
        case .firstBreath: "Votre première dictée"
        case .earlyBird: "Une dictée avant 8\u{00A0}h"
        case .hundredTimes: "100 dictées"
        case .chatterbox: "10\u{00A0}000 mots dictés"
        case .tourOfApps: "Dicté dans 10 apps différentes"
        case .goldenQuill: "30 jours d’affilée"
        }
    }

    /// Vrai si la progression de tous les Mac du compte le mérite. `dictationHour` : heure locale de la dictée qui vient
    /// d'être faite.
    func isEarned(by progress: ProgressView, streak: Int, dictationHour: Int?) -> Bool {
        switch self {
        case .firstBreath: progress.dictations >= 1
        case .earlyBird: (dictationHour ?? 24) < 8
        case .hundredTimes: progress.dictations >= 100
        case .chatterbox: progress.words >= 10_000
        case .tourOfApps: progress.appCount >= 10
        case .goldenQuill: streak >= 30
        }
    }
}
