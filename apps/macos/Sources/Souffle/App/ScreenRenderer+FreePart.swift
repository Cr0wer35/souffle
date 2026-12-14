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
        try render("home-offers-week-used-up")
        home.account.showForRendering(.signedIn(sampleFreeAccount(wordsLeft: 1_000)))
        home.offers.open(.trialEnded)
        try render("home-offers-trial-ended")
        home.offers.close()
    }

    private static func sampleFreeAccount(wordsLeft: Int) -> Account {
        let week = FreeWeek(wordsLeft: wordsLeft, meetingSecondsLeft: 18 * 60, resetsAt: Date().addingTimeInterval(3 * 86_400))
        return Account(email: "claire@exemple.fr", trialEndsAt: Date().addingTimeInterval(-86_400), plan: "free", freeWeek: week)
    }
}
