import Foundation
import SouffleCore
import SwiftUI

/// Après l'essai : la carte de la semaine gratuite, ce qu'en dit le compte, et les feuilles qui l'annoncent.
extension ScreenRenderer {
    static func renderFreePart(_ home: HomeModel, to directory: URL) throws {
        home.tab = .home
        home.revealedTab = .home
        func render(_ name: String) throws {
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: name, to: directory)
        }
        for (name, words) in [("free", 380), ("free-low", 180), ("free-used-up", 0)] {
            home.account.showForRendering(.signedIn(sampleFreeAccount(wordsLeft: words)))
            try render("home-\(name)")
            try write(AccountSection(model: home.account).frame(width: 640).padding(40).background(Color.white),
                      name: "account-\(name)", to: directory)
        }
        home.offers.open(.weekUsedUp)
        try render("home-offers-closed")
        home.offers.close()
        try renderOffers(home, render)
        try renderSubscription(home, render, to: directory)
        home.billing.showForRendering(nil)
    }

    /// Les trois offres, dans les trois moments où elles se montrent, puis le merci.
    private static func renderOffers(_ home: HomeModel, _ render: (String) throws -> Void) throws {
        let billing = Billing(isOpen: true, lifetimeLeft: 63)
        home.billing.showForRendering(billing)
        home.offers.open(.weekUsedUp)
        try render("home-offers-week-used-up")
        home.offers.close()
        home.account.showForRendering(.signedIn(sampleFreeAccount(wordsLeft: 380)))
        try render("home-free-offers")
        home.offers.open(.trialEnded)
        try render("home-offers-trial-ended")
        home.offers.open(.asked)
        home.offers.chosen = .lifetime
        home.billing.showForRendering(billing, note: .notConfirmed)
        try render("home-offers-asked")
        home.offers.thankForRendering(.year)
        try render("home-offers-thanks")
        home.offers.close()
    }

    /// Qui paie : Réglages › Compte selon l'état de l'abonnement, et la carte refusée dans la barre latérale.
    private static func renderSubscription(_ home: HomeModel, _ render: (String) throws -> Void, to directory: URL) throws {
        func account(_ plan: String) {
            home.account.showForRendering(.signedIn(Account(email: "claire@exemple.fr", trialEndsAt: .distantPast, plan: plan)))
        }
        account("subscriber")
        for state in ["active", "ending", "card_refused"] {
            let end = Date().addingTimeInterval(state == "active" ? 300 * 86_400 : 5 * 86_400)
            let subscription = Billing.Subscription(offer: "year", state: state, endsAt: end)
            home.billing.showForRendering(Billing(isOpen: true, lifetimeLeft: state == "active" ? 63 : 0, subscription: subscription))
            home.settingsSection = .account
            home.tab = .settings
            home.revealedTab = .settings
            try render("settings-account-\(state.replacing("_", with: "-"))")
        }
        try renderLeaving(home, render)
        home.billing.showForRendering(Billing(isOpen: true, lifetimeLeft: 0, subscription: Billing.Subscription(
            offer: "year", state: "card_refused", endsAt: Date().addingTimeInterval(5 * 86_400))))
        home.tab = .home
        home.revealedTab = .home
        try render("home-card-refused")
        // Les jours de grâce passés : revenu au gratuit, l'abonnement attend toujours une carte.
        home.account.showForRendering(.signedIn(sampleFreeAccount(wordsLeft: 0)))
        let late = Billing.Subscription(offer: "year", state: "card_refused", endsAt: Date().addingTimeInterval(-86_400))
        home.billing.showForRendering(Billing(isOpen: true, lifetimeLeft: 63, subscription: late))
        home.offers.open(.weekUsedUp)
        try render("home-offers-card-refused")
        home.offers.close()
        home.tab = .settings
        home.revealedTab = .settings
        try render("settings-account-card-refused-late")
        account("lifetime")
        home.tab = .settings
        home.revealedTab = .settings
        try render("settings-account-lifetime")
        home.tab = .home
        home.revealedTab = .home
    }

    /// Résilier et renoncer, depuis Réglages › Compte, dans les 14 jours de l'achat.
    private static func renderLeaving(_ home: HomeModel, _ render: (String) throws -> Void) throws {
        func billing(_ state: String, canTakeOffer: Bool) -> Billing {
            let subscription = Billing.Subscription(offer: "month", state: state, endsAt: Date().addingTimeInterval(28 * 86_400))
            return Billing(isOpen: true, lifetimeLeft: 0, subscription: subscription,
                           withdrawUntil: Date().addingTimeInterval(12 * 86_400), refundCents: 899, canTakeOffer: canTakeOffer)
        }
        home.billing.showForRendering(billing("active", canTakeOffer: true))
        try render("settings-account-first-days")
        home.leaving.showForRendering(.stop, reason: .littleUse)
        try render("leaving-stop")
        home.leaving.showForRendering(.stop, error: SouffleAPIError.upstreamUnavailable.message)
        try render("leaving-stop-failed")
        home.leaving.showForRendering(.withdraw)
        try render("leaving-withdraw")
        home.leaving.showForRendering(.stayed)
        try render("leaving-stayed")
        home.billing.showForRendering(billing("ending", canTakeOffer: false))
        home.leaving.showForRendering(.stopped)
        try render("leaving-stopped")
        home.leaving.showForRendering(nil)
        try render("settings-account-ending-first-days")
        home.leaving.showForRendering(.withdrawn(Billing.Refund(state: "sent", cents: 899, owedBy: Date())))
        try render("leaving-withdrawn")
        home.leaving.showForRendering(.withdrawn(Billing.Refund(state: "pending", cents: 899, owedBy: Date().addingTimeInterval(14 * 86_400))))
        try render("leaving-withdrawn-pending")
        home.leaving.showForRendering(nil)
        let refund = Billing.Refund(state: "pending", cents: 899, owedBy: Date().addingTimeInterval(14 * 86_400))
        home.billing.showForRendering(Billing(isOpen: true, lifetimeLeft: 0, refund: refund))
        home.account.showForRendering(.signedIn(sampleFreeAccount(wordsLeft: 1_000)))
        try render("settings-account-refund-pending")
    }

    private static func sampleFreeAccount(wordsLeft: Int) -> Account {
        let week = FreeWeek(wordsLeft: wordsLeft, meetingSecondsLeft: 18 * 60, resetsAt: Date().addingTimeInterval(3 * 86_400))
        return Account(email: "claire@exemple.fr", trialEndsAt: Date().addingTimeInterval(-86_400), plan: "free", freeWeek: week)
    }
}
