import Foundation

/// Où en est l'essai. Calculé ici à partir de la date de fin : l'app reste ouverte des jours, un nombre rendu une fois
/// par le serveur serait vite faux.
public enum Trial: Equatable, Sendable {
    case running(daysLeft: Int)
    case over
    /// Une autre offre, y compris une que cette version ne connaît pas.
    case notInTrial

    /// La même règle que `trial_days_left` du serveur : un jour commencé compte.
    public init(_ account: Account, now: Date) {
        let left = account.trialEndsAt.timeIntervalSince(now)
        switch account.plan {
        case "trial" where left > 0: self = .running(daysLeft: Int((left / 86_400).rounded(.up)))
        case "trial", "expired": self = .over
        default: self = .notInTrial
        }
    }

    public var title: String? {
        switch self {
        case .running(let days): "Il vous reste \(days)\u{00A0}\(days == 1 ? "jour" : "jours") d’essai"
        case .over: "Essai terminé"
        case .notInTrial: nil
        }
    }
}
