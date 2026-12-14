import Observation
import SouffleCore

/// La feuille de fin d'essai et de semaine utilisée. Jamais pendant une dictée.
@MainActor
@Observable
final class OffersModel {
    enum Reason: Equatable {
        case trialEnded
        case weekUsedUp
    }

    /// Pourquoi la feuille est ouverte ; nil quand elle ne l'est pas.
    private(set) var reason: Reason?

    func open(_ reason: Reason) {
        self.reason = reason
    }

    func close() {
        reason = nil
    }

    /// Une seule fois par Mac, à la première ouverture de la fenêtre après l'essai.
    func announceTrialEnd(_ plan: AccountPlan) {
        guard reason == nil, case .free = plan, !Preferences.trialEndAnnounced else { return }
        Preferences.trialEndAnnounced = true
        reason = .trialEnded
    }
}
