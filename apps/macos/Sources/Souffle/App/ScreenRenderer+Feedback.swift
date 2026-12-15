import Foundation
import SouffleCore
import SwiftUI

extension ScreenRenderer {
    /// « Votre avis » : à écrire, envoi raté, envoyé, puis sans compte (une adresse où répondre est demandée).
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
        let wrong = DictationRecord(date: Date(), appName: "Messages", words: 7, latencyMs: nil,
                                    text: "On se voit chez ma elle à 14\u{00A0}h.", heard: "on se voit chez Maëlle à quatorze heures")
        home.feedback.showForRendering(.writing, dictation: wrong)
        try render("dictation")
        let long = DictationRecord(date: Date(), appName: "Notes", words: 200, latencyMs: nil,
                                   text: String(repeating: "Penser à relancer Claire pour la maquette. ", count: 14),
                                   heard: String(repeating: "penser à relancer Claire pour la maquette ", count: 14))
        home.feedback.showForRendering(.writing, dictation: long)
        try render("dictation-long")
        home.account.showForRendering(.signedOut)
        home.feedback.showForRendering(.writing, message: text)
        try render("no-account")
        home.feedback.showForRendering(.sent, answerable: false)
        try render("no-account-sent")
        home.feedback.showForRendering(.writing)
        home.feedback.close()
    }
}
