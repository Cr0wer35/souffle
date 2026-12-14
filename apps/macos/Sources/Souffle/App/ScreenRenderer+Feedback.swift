import Foundation
import SouffleCore
import SwiftUI

extension ScreenRenderer {
    /// « Votre avis » : à écrire, envoi raté, envoyé, puis sans compte (un e-mail est préparé).
    static func renderFeedback(_ home: HomeModel, to directory: URL) throws {
        func render(_ name: String) throws {
            try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                      name: "feedback-\(name)", to: directory)
        }
        let text = "Quand je dicte dans Notes, la première phrase perd sa majuscule."
        home.account.showForRendering(.signedIn(sampleAccount(daysLeft: 12)))
        home.feedback.showForRendering(.writing)
        try render("empty")
        home.feedback.showForRendering(.writing, message: text)
        try render("written")
        home.feedback.showForRendering(.writing, message: text, failure: SouffleAPIError.offline.message)
        try render("failed")
        home.feedback.showForRendering(.sent)
        try render("sent")
        home.account.showForRendering(.signedOut)
        home.feedback.showForRendering(.writing, message: text)
        try render("by-mail")
        home.feedback.showForRendering(.writing)
        home.feedback.close()
    }
}
