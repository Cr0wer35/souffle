import Foundation
import Observation
import SouffleCore

/// État du compte Souffle, montré dans Réglages › Compte. Une seule instance, partagée par l'app.
/// Ne lit ni le Trousseau ni le réseau à sa création : `restore()` le fait au lancement.
@MainActor
@Observable
final class AccountModel {
    enum Phase: Equatable {
        case signedOut
        /// « Recevoir le lien » envoyé, réponse attendue.
        case sendingLink(email: String)
        /// Le lien et le code sont partis vers cette adresse : le champ du code s'affiche.
        case linkSent(SentLink)
        /// Lien ou code en cours d'échange contre une session. `sentTo` : l'adresse saisie ici, s'il y en a une
        /// (un lien ouvert depuis un autre lancement n'en a pas).
        case openingSession(sentTo: String?)
        /// Une session est gardée ; le compte est en cours de lecture.
        case restoring
        /// Une session est gardée mais le serveur n'a pas pu être joint : l'adresse n'est pas connue.
        case unreachable
        case signedIn(Account)
        /// Déconnexion ou suppression en cours.
        case leaving(Account)
    }

    struct SentLink: Equatable {
        let email: String
        /// À rendre avec le code de cet e-mail.
        let requestId: UUID
    }

    private(set) var phase: Phase = .signedOut
    /// Saisie de l'adresse.
    var email = ""
    /// Saisie du code : 6 chiffres au plus, le reste est retiré à la frappe ou au collage.
    var code = "" {
        didSet {
            let digits = SignInCode.digits(code)
            if digits != code { code = digits }
        }
    }
    /// Le dernier échec, en français, affiché sous le champ.
    private(set) var error: String?
    /// Confirmation de « Supprimer mon compte » ouverte.
    var confirmsDeletion = false

    @ObservationIgnored private let client: AccountClient
    /// Le compte est lu : `newSession` après une connexion faite ici, faux pour une session gardée (au lancement).
    @ObservationIgnored var onSignedIn: ((_ newSession: Bool) -> Void)?
    /// La session est oubliée sur ce Mac : déconnexion, session refusée par le serveur, compte supprimé.
    @ObservationIgnored var onSessionClosed: (() -> Void)?
    /// Le compte est supprimé du serveur ; appelé avant `onSessionClosed`.
    @ObservationIgnored var onAccountDeleted: (() -> Void)?

    init(client: AccountClient) {
        self.client = client
    }

    var canSendLink: Bool {
        email.contains("@") && !isBusy
    }

    var canSubmitCode: Bool {
        if case .linkSent = phase { return SignInCode.isComplete(code) }
        return false
    }

    /// Une session est ouverte sur ce Mac, que le compte ait pu être lu ou non.
    var hasSession: Bool {
        switch phase {
        case .restoring, .unreachable, .signedIn, .leaving: true
        case .signedOut, .sendingLink, .linkSent, .openingSession: false
        }
    }

    private var isBusy: Bool {
        switch phase {
        case .sendingLink, .openingSession, .restoring, .leaving: true
        case .signedOut, .linkSent, .unreachable, .signedIn: false
        }
    }

    // MARK: - Connexion

    /// Au lancement : une session gardée est vérifiée auprès du serveur, qui donne l'adresse du compte.
    func restore() {
        guard phase == .signedOut || phase == .unreachable, Credentials.session != nil else { return }
        phase = .restoring
        error = nil
        Task { await readAccount() }
    }

    /// Relit le compte connecté, à l'ouverture de la fenêtre ou quand le serveur refuse une dictée. Rien ne bouge à
    /// l'écran avant la réponse ; seule une session finie déconnecte, une panne ne change rien.
    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard case .signedIn(let known) = phase else {
            restore()
            return nil
        }
        guard let session = Credentials.session else { return nil }
        return Task {
            do throws(SouffleAPIError) {
                let account = try await client.account(session: session)
                if phase == .signedIn(known), account != known { phase = .signedIn(account) }
            } catch .signedOut {
                guard phase == .signedIn(known) else { return }
                forgetSession()
                fail(.signedOut, back: .signedOut, action: "Account refresh")
            } catch {
                Log.account.notice("Account not refreshed: \(error.rawValue, privacy: .public)")
            }
        }
    }

    /// « Réessayer » quand le serveur n'a pas pu être joint.
    func retry() {
        guard phase == .unreachable else { return }
        restore()
    }

    func sendLink() {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSendLink else { return }
        send(to: address, back: .signedOut)
    }

    /// « Recevoir un nouveau lien » : un nouvel e-mail, dont seul le code sera valable.
    func resendLink() {
        guard case .linkSent(let sent) = phase else { return }
        send(to: sent.email, back: phase)
    }

    /// « Changer d'adresse » : retour à la saisie, l'adresse gardée pour la corriger.
    func changeEmail() {
        guard case .linkSent(let sent) = phase else { return }
        email = sent.email
        code = ""
        error = nil
        phase = .signedOut
    }

    func submitCode() {
        guard canSubmitCode, case .linkSent(let sent) = phase else { return }
        open(.code(requestId: sent.requestId, code: code), after: sent)
    }

    /// `souffle://signin?token=…` ouvert depuis l'e-mail. Ignoré si un compte est déjà connecté ou en cours.
    func open(_ link: SignInLink) {
        switch phase {
        case .signedOut:
            open(.link(token: link.token), after: nil)
        case .linkSent(let sent):
            open(.link(token: link.token), after: sent)
        case .sendingLink, .openingSession, .restoring, .unreachable, .signedIn, .leaving:
            Log.account.notice("Sign-in link ignored: an account is already signed in or busy")
        }
    }

    /// `back` : où revenir si l'envoi échoue (la saisie de l'adresse, ou le code d'un envoi précédent).
    private func send(to address: String, back: Phase) {
        phase = .sendingLink(email: address)
        error = nil
        Task {
            do throws(SouffleAPIError) {
                let answer = try await client.requestLink(email: address)
                code = ""
                phase = .linkSent(SentLink(email: address, requestId: answer.requestId))
            } catch {
                email = address
                fail(error, back: back, action: "Sign-in link request")
            }
        }
    }

    /// `sent` : l'envoi en cours ici, pour y revenir si l'échange échoue.
    private func open(_ proof: SignInProof, after sent: SentLink?) {
        let back: Phase = sent.map { .linkSent($0) } ?? .signedOut
        phase = .openingSession(sentTo: sent?.email)
        error = nil
        Task {
            do throws(SouffleAPIError) {
                let response = try await client.openSession(proof)
                guard Credentials.setSession(response.session) else {
                    // Session ouverte mais impossible à garder : on la ferme plutôt que de la laisser valable.
                    try? await client.signOut(session: response.session)
                    phase = back
                    error = "Impossible d’enregistrer la connexion dans le Trousseau. Réessayez."
                    return
                }
                email = ""
                code = ""
                phase = .signedIn(response.account)
                Log.account.info("Signed in")
                onSignedIn?(true)
            } catch {
                fail(error, back: back, action: "Session opening")
            }
        }
    }

    private func readAccount() async {
        guard let session = Credentials.session else {
            phase = .signedOut
            return
        }
        do throws(SouffleAPIError) {
            phase = .signedIn(try await client.account(session: session))
            onSignedIn?(false)
        } catch .signedOut {
            forgetSession()
            fail(.signedOut, back: .signedOut, action: "Account read")
        } catch {
            fail(error, back: .unreachable, action: "Account read")
        }
    }

    // MARK: - Comment avez-vous connu Souffle ?

    /// Un seul essai, sans rien dire en cas d'échec : la question est facultative. Le journal garde le code d'erreur,
    /// jamais la réponse.
    func tell(_ answer: HeardFrom) {
        guard case .signedIn = phase, let session = Credentials.session else { return }
        Task {
            do throws(SouffleAPIError) {
                try await client.tell(answer, session: session)
            } catch {
                Log.account.notice("Source not sent: \(error.rawValue, privacy: .public)")
            }
        }
    }

    // MARK: - Déconnexion, suppression

    /// La session est oubliée sur ce Mac même si le serveur ne répond pas : se déconnecter marche toujours.
    func signOut() {
        guard let session = Credentials.session else { return }
        switch phase {
        case .signedIn(let account): phase = .leaving(account)
        case .unreachable: break
        case .signedOut, .sendingLink, .linkSent, .openingSession, .restoring, .leaving: return
        }
        error = nil
        Task {
            do throws(SouffleAPIError) {
                try await client.signOut(session: session)
            } catch {
                Log.account.error("Sign-out not confirmed by the server: \(error.rawValue, privacy: .public)")
            }
            forgetSession()
            phase = .signedOut
            Log.account.info("Signed out")
        }
    }

    /// Après confirmation. Le compte n'est oublié ici qu'une fois effacé du serveur.
    func deleteAccount() {
        confirmsDeletion = false
        guard case .signedIn(let account) = phase, let session = Credentials.session else { return }
        phase = .leaving(account)
        error = nil
        Task {
            do throws(SouffleAPIError) {
                try await client.deleteAccount(session: session)
                // Avant d'oublier la session : la progression sait encore si le compte supprimé était le sien.
                onAccountDeleted?()
                forgetSession()
                phase = .signedOut
                Log.account.info("Account deleted")
            } catch .signedOut {
                forgetSession()
                fail(.signedOut, back: .signedOut, action: "Account deletion")
            } catch {
                fail(error, back: .signedIn(account), action: "Account deletion")
                // Le serveur arrête l'abonnement chez Stripe avant d'effacer le compte. Une carte refusée laisse un abonnement
                // à qui est revenu au gratuit.
                let neverPaid = if case .trial = AccountPlan(account, now: Date()) { true } else { false }
                let kept = neverPaid ? "Rien n’a été supprimé."
                    : "Votre compte n’est pas supprimé. Si vous aviez un abonnement, il a pu être arrêté."
                self.error = "\(kept) \(error.message)"
            }
        }
    }

    private func forgetSession() {
        if !Credentials.setSession(nil) {
            Log.account.error("Session could not be removed from the Keychain")
        }
        onSessionClosed?()
    }

    /// Le code d'erreur va dans le journal (jamais l'adresse, le jeton ni le code saisi), la phrase sous le champ.
    private func fail(_ failure: SouffleAPIError, back: Phase, action: String) {
        Log.account.error("\(action, privacy: .public) failed: \(failure.rawValue, privacy: .public)")
        phase = back
        error = failure.message
    }

    // MARK: - Rendu des écrans

    /// Outil de développement (`--render-screens`) : un état donné, sans réseau ni Trousseau.
    func showForRendering(_ phase: Phase, email: String = "", code: String = "", error: String? = nil) {
        self.phase = phase
        self.email = email
        self.code = code
        self.error = error
    }
}
