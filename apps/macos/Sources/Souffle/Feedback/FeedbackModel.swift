import AppKit
import Observation
import SouffleCore

/// « Votre avis », ou « Cette dictée est fausse » : ce que la personne écrit, puis son envoi. Ne journalise rien de ce qui est écrit.
@MainActor
@Observable
final class FeedbackModel {
    enum Phase { case writing, sending, sent }

    /// Reçoit aussi les réponses à nos e-mails de connexion. La boîte doit exister avant la bêta (`COOLIFY.md`).
    static let address = "bonjour@souffle.mathis-fumel.fr"

    private(set) var isShown = false
    private(set) var phase: Phase = .writing
    var kind: Feedback.Kind = .bug
    /// Gardé si la feuille se ferme ou si l'envoi échoue : seul un envoi réussi l'efface.
    var message = ""
    /// La dictée signalée depuis l'historique ; nil pour un avis.
    private(set) var dictation: DictationRecord?
    /// Ce que la dictée aurait dû écrire ; peut rester vide.
    var expected = ""
    /// Le dernier échec, en français.
    private(set) var failure: String?

    @ObservationIgnored private let account: AccountModel
    @ObservationIgnored private let client: SouffleAPIClient

    init(account: AccountModel, client: SouffleAPIClient = SouffleAPIClient(api: SouffleServer.api)) {
        self.account = account
        self.client = client
    }

    /// Sans compte (ses propres clés), il n'y a personne à qui rattacher l'avis : un e-mail est préparé.
    var goesByMail: Bool { !account.hasSession }

    private var feedback: Feedback {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let (app, system) = (SouffleServer.appVersion, "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
        if let dictation {
            return Feedback(heard: dictation.heard, written: dictation.text ?? "", expected: expected, appVersion: app, osVersion: system)
        }
        return Feedback(kind: kind, message: message, appVersion: app, osVersion: system)
    }

    var canSend: Bool { phase == .writing && feedback.canBeSent }
    var isTooLong: Bool { feedback.isTooLong }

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
        guard !goesByMail, let session = Credentials.session else {
            prepareMail()
            return
        }
        phase = .sending
        let (sent, feedback) = (message, feedback)
        Task {
            do throws(SouffleAPIError) {
                let body = try client.encode(feedback)
                try await client.send(client.api.urlRequest(.post, "v1/feedback", session: session, body: body))
                if feedback.kind == .dictation { expected = "" } else if message == sent { message = "" }
                phase = .sent
            } catch {
                Log.account.notice("Feedback not sent: \(error.rawValue, privacy: .public)")
                phase = .writing
                failure = Self.explanation(of: error)
            }
        }
    }

    /// Le texte reste ici : rien ne dit que l'e-mail est vraiment parti.
    private func prepareMail() {
        if NSWorkspace.shared.open(feedback.mail(to: Self.address)) {
            close()
        } else {
            failure = "Aucun logiciel d’e-mail ne s’est ouvert. Écrivez-nous à \(Self.address)."
        }
    }

    private static func explanation(of error: SouffleAPIError) -> String {
        error == .rateLimited ? "Dix avis en une journée, c’est le maximum. Le vôtre reste ici, réessayez demain." : error.message
    }

    /// Les états, pour le rendu des écrans en image.
    func showForRendering(_ phase: Phase, message: String = "", failure: String? = nil, dictation: DictationRecord? = nil) {
        (isShown, self.phase, self.message, self.failure) = (true, phase, message, failure)
        (self.dictation, expected) = (dictation, "")
    }
}
