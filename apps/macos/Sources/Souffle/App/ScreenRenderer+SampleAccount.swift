import Foundation
import SouffleCore

/// Le compte montré par les écrans rendus hors de l'app.
extension ScreenRenderer {
    static let sampleLink = AccountModel.SentLink(email: "claire@exemple.fr", requestId: UUID())

    static func sampleAccount(daysLeft: Int) -> Account {
        // Une heure avant la fin du dernier jour compté, pour un nombre stable pendant le rendu.
        Account(email: "claire@exemple.fr", trialEndsAt: Date().addingTimeInterval(Double(daysLeft) * 86_400 - 3_600), plan: "trial")
    }
}
