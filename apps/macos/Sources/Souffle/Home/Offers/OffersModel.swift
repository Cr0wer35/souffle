import Observation
import SouffleCore

/// La feuille des offres, puis celle qui remercie. Jamais pendant une dictée.
@MainActor
@Observable
final class OffersModel {
    enum Reason: Equatable {
        case trialEnded
        case weekUsedUp
        /// « Parler sans compter », « Voir les offres ».
        case asked
    }

    enum Sheet: Equatable {
        case offers(Reason)
        case thanks(Offer)
    }

    /// nil quand rien n'est ouvert.
    private(set) var sheet: Sheet?
    var chosen: Offer = .year

    @ObservationIgnored private let billing: BillingModel

    init(billing: BillingModel) {
        self.billing = billing
        billing.onPaid = { [weak self] in self?.sheet = .thanks($0) }
    }

    func open(_ reason: Reason) {
        chosen = .year
        billing.clearNote()
        sheet = .offers(reason)
    }

    func close() {
        sheet = nil
    }

    /// Une seule fois par Mac, à la première ouverture de la fenêtre après l'essai.
    func announceTrialEnd(_ plan: AccountPlan) async {
        switch plan {
        case .free: break
        // Après un abonnement arrêté, « Votre essai est fini » serait faux.
        case .subscriber, .lifetime:
            Preferences.trialEndAnnounced = true
            return
        case .trial, .other: return
        }
        guard !Preferences.trialEndAnnounced else { return }
        // Les offres d'abord : la feuille ne doit pas changer de taille sous les yeux.
        if billing.billing == nil { await billing.refresh() }
        guard sheet == nil, !Preferences.trialEndAnnounced else { return }
        Preferences.trialEndAnnounced = true
        open(.trialEnded)
    }

    /// Outil de développement (`--render-screens`).
    func thankForRendering(_ offer: Offer) {
        sheet = .thanks(offer)
    }
}
