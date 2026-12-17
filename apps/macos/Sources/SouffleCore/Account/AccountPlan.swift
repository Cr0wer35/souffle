import Foundation

/// Ce que le compte permet. Calculé ici à partir des dates : l'app reste ouverte des jours, un état rendu une fois par le
/// serveur serait vite faux.
public enum AccountPlan: Equatable, Sendable {
    case trial(daysLeft: Int)
    /// Après l'essai : un peu chaque semaine.
    case free(FreeWeek)
    case subscriber
    /// Payé une fois, pour toujours.
    case lifetime
    /// Une autre offre, y compris une que cette version ne connaît pas.
    case other

    /// Un jour d'essai commencé compte.
    public init(_ account: Account, now: Date) {
        let left = account.trialEndsAt.timeIntervalSince(now)
        switch account.plan {
        case "trial" where left > 0: self = .trial(daysLeft: Int((left / 86_400).rounded(.up)))
        case "trial", "free": self = .free((account.freeWeek ?? .untouched).at(now))
        case "subscriber": self = .subscriber
        case "lifetime": self = .lifetime
        default: self = .other
        }
    }

    /// Le serveur a vu passer le paiement de cette offre.
    public func includes(_ offer: Offer) -> Bool {
        self == .lifetime || (self == .subscriber && offer != .lifetime)
    }

    /// Les jours d'essai qui restent, en haut de l'Accueil ; nil hors de l'essai.
    public var trialTitle: String? {
        guard case .trial(let days) = self else { return nil }
        return "Il vous reste \(days)\u{00A0}\(days == 1 ? "jour" : "jours") d’essai"
    }
}
