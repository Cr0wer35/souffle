import Foundation
import SouffleCore

/// Envoie la progression au compte et la retrouve : après une connexion, au lancement, puis au plus une fois par heure
/// quand elle a changé. Rien sans connexion, rien en quittant, rien sur le chemin d'une dictée : les appels se font à
/// part, l'un après l'autre. Les décisions sont dans `ProgressLedger` ; `ProgressStore` reste le seul à écrire le fichier.
/// Le journal garde des codes et des états, jamais un nombre de la progression.
@MainActor
final class ProgressSync {
    /// Le temps entre deux regards sur l'heure du prochain envoi.
    private static let checkInterval: TimeInterval = 5 * 60

    private let store: ProgressStore
    private let account: AccountModel
    private let client: AccountClient
    private var lastAttempt: Date?
    private var running = false
    /// Une connexion arrivée pendant un envoi : le total est relu juste après.
    private var readAgain = false
    private var timer: Timer?

    init(store: ProgressStore, account: AccountModel, client: AccountClient) {
        self.store = store
        self.account = account
        self.client = client
    }

    /// Au lancement, avant que le compte ne soit relu.
    func start() {
        account.onSignedIn = { [weak self] newSession in self?.signedIn(newSession: newSession) }
        timer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sendIfDue() }
        }
    }

    private func signedIn(newSession: Bool) {
        if newSession { store.update { $0.sessionOpened() } }
        sync(readFirst: true)
    }

    private func sendIfDue() {
        guard store.ledger.sendDue(lastAttempt: lastAttempt, now: Date()) else { return }
        sync(readFirst: false)
    }

    /// `readFirst` : relire le total d'abord, pour savoir à quel compte on parle (lancement, connexion).
    private func sync(readFirst: Bool) {
        guard !running else {
            readAgain = readAgain || readFirst
            return
        }
        guard case .signedIn = account.phase, let session = Credentials.session else { return }
        running = true
        lastAttempt = Date()
        Task {
            await run(readFirst: readFirst, session: session)
            running = false
            if readAgain {
                readAgain = false
                sync(readFirst: true)
            }
        }
    }

    /// Jusqu'à ce que tout soit envoyé, ou au premier échec : le reste attend le prochain essai.
    private func run(readFirst: Bool, session: String) async {
        var step = readFirst ? ProgressSyncStep.read : store.update { $0.nextStep() }
        while step != .done {
            do throws(SouffleAPIError) {
                try await perform(step, session: session)
            } catch {
                guard case .send(let batch) = step, error == .invalidRequest else {
                    Log.account.notice("Progress not sent: \(error.rawValue, privacy: .public)")
                    return
                }
                // Un défaut de l'app : le même lot serait refusé de nouveau.
                Log.account.error("Progress batch refused as malformed, dropped")
                store.update { $0.rejected(batch.id) }
            }
            step = store.update { $0.nextStep() }
        }
        Log.account.info("Progress \(String(describing: self.store.ledger.state), privacy: .public)")
    }

    private func perform(_ step: ProgressSyncStep, session: String) async throws(SouffleAPIError) {
        switch step {
        case .read:
            let total = try await client.progress(session: session)
            store.update { $0.received(total) }
        case .send(let batch):
            let total = try await client.send(batch, session: session)
            store.update { $0.sent(batch.id, total: total) }
        case .done:
            break
        }
    }
}
