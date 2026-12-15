import Foundation
import Observation
import SouffleCore

/// « Votre avis », ou « Cette dictée est fausse » : ce que la personne écrit, puis son envoi. Ne journalise rien de ce qui est écrit.
@MainActor
@Observable
final class FeedbackModel {
    enum Phase { case writing, sending, sent }

    private(set) var isShown = false
    private(set) var phase: Phase = .writing
    var kind: Feedback.Kind = .bug
    /// Gardé si la feuille se ferme ou si l'envoi échoue : seul un envoi réussi l'efface.
    var message = ""
    /// La dictée signalée depuis l'historique ; nil pour un avis.
    private(set) var dictation: DictationRecord?
    /// Ce que la dictée aurait dû écrire ; peut rester vide.
    var expected = ""
    /// Sans compte : où lui répondre, si la personne le veut.
    var replyTo = ""
    /// Le dernier échec, en français.
    private(set) var failure: String?

    @ObservationIgnored private let account: AccountModel
    @ObservationIgnored private let client: SouffleAPIClient

    init(account: AccountModel, client: SouffleAPIClient = SouffleAPIClient(api: SouffleServer.api)) {
        self.account = account
        self.client = client
    }

    /// Sans compte (ses propres clés), l'avis part quand même au serveur ; seule l'adresse où répondre manque.
    var asksForAddress: Bool { !account.hasSession }

    /// Après l'envoi : peut-on promettre une réponse ?
    private(set) var canBeAnswered = true

    private var feedback: Feedback {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let (app, system) = (SouffleServer.appVersion, "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
        if let dictation {
            return Feedback(heard: dictation.heard, written: dictation.text ?? "", expected: expected, appVersion: app, osVersion: system)
                .replying(to: asksForAddress ? replyTo : "")
        }
        return Feedback(kind: kind, message: message, appVersion: app, osVersion: system).replying(to: asksForAddress ? replyTo : "")
    }

    var canSend: Bool { phase == .writing && feedback.canBeSent }
    var isTooLong: Bool { feedback.isTooLong }
    var replyToLooksRight: Bool { feedback.replyToLooksRight }

    func open() {
        show(nil)
    }

    func report(_ dictation: DictationRecord) {
        if dictation.id != self.dictation?.id { expected = "" }
        show(dictation)
    }

    private func show(_ dictation: DictationRecord?) {
        // Un envoi en cours se finit sur sa propre feuille.
        guard phase != .sending else { return isShown = true }
        self.dictation = dictation
        phase = .writing
        failure = nil
        isShown = true
    }

    func close() {
        isShown = false
    }

    func send() {
        guard canSend else { return }
        failure = nil
        let session = account.hasSession ? Credentials.session : nil
        phase = .sending
        let (sent, feedback) = (message, feedback)
        Task {
            do throws(SouffleAPIError) {
                let body = try client.encode(feedback)
                try await client.send(client.api.urlRequest(.post, "v1/feedback", session: session, body: body))
                canBeAnswered = session != nil || feedback.replyTo != nil
                if feedback.kind == .dictation { expected = "" } else if message == sent { message = "" }
                phase = .sent
            } catch {
                Log.account.notice("Feedback not sent: \(error.rawValue, privacy: .public)")
                phase = .writing
                failure = Self.explanation(of: error)
            }
        }
    }

    private static func explanation(of error: SouffleAPIError) -> String {
        error == .rateLimited ? "Vous nous avez beaucoup écrit aujourd’hui. Votre avis reste ici, réessayez plus tard." : error.message
    }

    /// Les états, pour le rendu des écrans en image.
    func showForRendering(_ phase: Phase, message: String = "", failure: String? = nil, dictation: DictationRecord? = nil,
                          answerable: Bool = true) {
        (isShown, self.phase, self.message, self.failure, canBeAnswered) = (true, phase, message, failure, answerable)
        (self.dictation, expected) = (dictation, "")
    }
}
