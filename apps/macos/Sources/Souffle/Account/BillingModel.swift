import AppKit
import Observation
import SouffleCore

/// Payer et gérer son abonnement : les pages s'ouvrent chez Stripe, dans le navigateur. Rien n'est accordé ici ; l'offre
/// change quand le serveur le dit (`AccountModel`).
@MainActor
@Observable
final class BillingModel {
    /// Ce que l'app dit sous le bouton.
    enum Note: Equatable {
        case pageOpened
        /// De retour de la page de paiement : le compte est relu.
        case checking
        case notConfirmed
        case lastPlaceGone
        case failed(String)
    }

    private(set) var billing: Billing?
    private(set) var isOpening = false
    private(set) var note: Note?
    /// L'offre dont la page de paiement a été ouverte, jusqu'à ce que le serveur la confirme.
    private(set) var awaited: Offer?
    @ObservationIgnored var onPaid: (Offer) -> Void = { _ in }

    /// Stripe prévient le serveur en quelques secondes.
    private static let tries = 10
    private static let pause = Duration.seconds(2)

    @ObservationIgnored private let account: AccountModel
    @ObservationIgnored private let client: AccountClient
    @ObservationIgnored private var checking: Task<Void, Never>?
    /// La page de gestion a été ouverte : ce qui y a été changé est relu au retour.
    @ObservationIgnored private var isManaging = false

    init(account: AccountModel, client: AccountClient = SouffleServer.accountClient()) {
        self.account = account
        self.client = client
    }

    /// Quelque chose à vendre à ce compte.
    var isOpen: Bool { billing?.isOpen == true }

    private var plan: AccountPlan {
        guard case .signedIn(let account) = account.phase else { return .other }
        return AccountPlan(account, now: Date())
    }

    /// Une panne laisse ce qui était connu.
    func refresh() async {
        guard case .signedIn(let known) = account.phase, let session = Credentials.session else {
            billing = nil
            return
        }
        do throws(SouffleAPIError) {
            let read = try await client.billing(session: session)
            // Un autre compte a pu se connecter entre-temps.
            if case .signedIn(let now) = account.phase, now.email == known.email { billing = read }
        } catch {
            Log.account.notice("Billing not read: \(error.rawValue, privacy: .public)")
        }
    }

    func clearNote() {
        note = nil
    }

    // MARK: - Les pages de Stripe

    func pay(_ offer: Offer) {
        open { client, session throws(SouffleAPIError) in
            try await client.checkout(offer, session: session)
        } opened: { [self] in
            awaited = offer
            note = .pageOpened
        }
    }

    func manage() {
        open { client, session throws(SouffleAPIError) in
            try await client.portal(session: session)
        } opened: { [self] in
            // Un paiement laissé en route n'est plus attendu : le retour ne doit pas le chercher.
            awaited = nil
            isManaging = true
        }
    }

    private func open(_ page: @escaping @Sendable (AccountClient, String) async throws(SouffleAPIError) -> StripePage,
                      opened: @escaping () -> Void) {
        guard !isOpening, let session = Credentials.session else { return }
        isOpening = true
        note = nil
        Task {
            do throws(SouffleAPIError) {
                let page = try await page(client, session)
                guard let url = page.safeURL, NSWorkspace.shared.open(url) else { throw .internal }
                opened()
            } catch {
                Log.account.error("Stripe page not opened: \(error.rawValue, privacy: .public)")
                note = .failed(error.message)
                // L'app n'était pas à jour : payé depuis un autre Mac, ou dernière place partie.
                if [.alreadyPaid, .cardRefused, .offerClosed].contains(error) { await readAgain() }
            }
            isOpening = false
        }
    }

    // MARK: - Au retour

    /// La page de retour a été cliquée. Faux si aucun paiement n'était attendu : la personne revient de la gestion de son
    /// abonnement.
    @discardableResult
    func cameBack(_ link: BillingLink) -> Bool {
        guard let offer = awaited else {
            isManaging = false
            Task { await readAgain() }
            return false
        }
        switch link {
        case .cancelled:
            checking?.cancel()
            awaited = nil
            note = nil
        case .done:
            checking?.cancel()
            note = .checking
            checking = Task { await check(offer, tries: Self.tries) }
        }
        return true
    }

    /// L'app repasse devant sans que la page de retour ait été cliquée.
    func checkIfAwaited() {
        if isManaging {
            isManaging = false
            Task { await readAgain() }
        }
        guard let offer = awaited, note != .checking else { return }
        checking?.cancel()
        checking = Task { await check(offer, tries: 1) }
    }

    func readAgain() async {
        await account.refresh()?.value
        await refresh()
    }

    /// Ce que le serveur répond à une demande de `LeavingModel` ; ce que le compte permet a pu changer avec.
    func adopt(_ read: Billing) async {
        billing = read
        await account.refresh()?.value
    }

    private func check(_ offer: Offer, tries: Int) async {
        for attempt in 1...tries {
            await account.refresh()?.value
            if Task.isCancelled { return }
            if plan.includes(offer) {
                awaited = nil
                note = nil
                onPaid(offer)
                await refresh()
                return
            }
            if attempt < tries { try? await Task.sleep(for: Self.pause) }
            if Task.isCancelled { return }
        }
        guard note == .checking else { return }
        await refresh()
        if Task.isCancelled { return }
        note = offer == .lifetime && billing?.lifetimeLeft == 0 ? .lastPlaceGone : .notConfirmed
    }

    // MARK: - Rendu des écrans

    /// Outil de développement (`--render-screens`) : sans réseau ni Trousseau.
    func showForRendering(_ billing: Billing?, note: Note? = nil) {
        self.billing = billing
        self.note = note
    }
}

extension BillingModel.Note {
    var text: String {
        switch self {
        case .pageOpened: "La page de paiement est ouverte dans votre navigateur."
        case .checking: "On vérifie votre paiement…"
        case .notConfirmed: "Votre paiement n’est pas encore confirmé. S’il est passé, Souffle se met à jour tout seul."
        case .lastPlaceGone: "La dernière place vient de partir. Si votre paiement est passé, il vous est remboursé."
        case .failed(let message): message
        }
    }
}
