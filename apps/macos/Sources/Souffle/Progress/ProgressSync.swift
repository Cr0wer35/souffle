import Foundation
import IOKit
import SouffleCore

/// Envoie la progression au compte et la retrouve : après une connexion, au lancement, puis au plus une fois par heure
/// quand elle a changé. Dès qu'une session existe, que le compte soit relu ou non (un lancement hors ligne le laisse
/// « injoignable ») : le total dit lui-même de quel compte il s'agit. Rien sans session, rien en quittant, rien sur le
/// chemin d'une dictée : les appels se font à part, l'un après l'autre. Les décisions sont dans `ProgressLedger` ; `ProgressStore` reste le seul à écrire le fichier.
/// Le journal garde des codes, des états et combien d'entrées un lot a laissées de côté, jamais un nombre ni une valeur de
/// la progression.
@MainActor
final class ProgressSync {
    /// Le temps entre deux regards sur l'heure du prochain envoi ; et entre deux essais de lire le total, tant qu'il n'a
    /// pas été lu pour la session.
    private static let checkInterval: TimeInterval = 5 * 60

    private let store: ProgressStore
    private let account: AccountModel
    private let client: AccountClient
    private var lastAttempt: Date?
    /// La session dont un total a été reçu depuis le lancement.
    private var readSession: String?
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
        let check = store.update { $0.checkMachine(number: Self.hardwareNumber(), salt: Self.newSalt()) }
        if check == .copied { Log.account.notice("Progress copied from another Mac: its open batches are sealed") }
        store.onErasedEverywhere = { [weak self] in self?.sync(readFirst: false) }
        account.onSignedIn = { [weak self] newSession in self?.signedIn(newSession: newSession) }
        account.onSessionClosed = { [weak self] in self?.store.update { $0.sessionClosed() } }
        account.onAccountDeleted = { [weak self] in self?.store.accountDeleted() }
        timer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        sync(readFirst: true)
    }

    /// `newSession` faux : le compte d'une session gardée vient d'être relu ; le total l'a souvent été déjà, au lancement.
    private func signedIn(newSession: Bool) {
        if newSession {
            store.update { $0.sessionOpened() }
        } else if running || readSession == Credentials.session {
            return
        }
        sync(readFirst: true)
    }

    private func tick() {
        if let session = Credentials.session, session != readSession {
            sync(readFirst: true)
            return
        }
        guard store.ledger.sendDue(lastAttempt: lastAttempt, now: Date()) else { return }
        sync(readFirst: false)
    }

    /// `readFirst` : relire le total d'abord, pour savoir à quel compte on parle (lancement, connexion).
    private func sync(readFirst: Bool) {
        guard !running else {
            readAgain = readAgain || readFirst
            return
        }
        guard let session = Credentials.session else { return }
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

    /// Jusqu'à ce que tout soit envoyé, au premier échec, ou à un changement de session : le reste attend le prochain
    /// essai.
    private func run(readFirst: Bool, session: String) async {
        var step = readFirst ? ProgressSyncStep.read : store.update { $0.nextStep(now: Date()) }
        // Une autre session : la connexion qui l'a ouverte relance l'envoi avec elle (`readAgain`).
        while step != .done, isCurrent(session) {
            if case .send(_, let leftOut) = step, leftOut > 0 {
                Log.account.error("Progress batch: \(leftOut, privacy: .public) days, styles or badges the server refuses left out")
            }
            do throws(SouffleAPIError) {
                try await perform(step, session: session)
            } catch {
                if case .erase = step, error == .invalidRequest {
                    // Un défaut de l'app ou du chemin : l'effacement reste en tête et bloque les lots jusqu'à sa correction.
                    Log.account.error("Progress erase refused as malformed")
                }
                guard case .send(let batch, _) = step, error == .invalidRequest else {
                    Log.account.notice("Progress not sent: \(error.rawValue, privacy: .public)")
                    return
                }
                // Un défaut de l'app : le même lot serait refusé de nouveau.
                Log.account.error("Progress batch refused as malformed, dropped")
                store.update { $0.rejected(batch.id) }
            }
            step = store.update { $0.nextStep(now: Date()) }
        }
        Log.account.info("Progress \(String(describing: self.store.ledger.state), privacy: .public)")
    }

    /// Une réponse arrivée après un changement de session parle peut-être d'un autre compte : elle est laissée, et le
    /// total relu avec la nouvelle session.
    private func perform(_ step: ProgressSyncStep, session: String) async throws(SouffleAPIError) {
        switch step {
        case .read:
            let total = try await client.progress(session: session)
            guard isCurrent(session) else { return }
            readSession = session
            store.update { $0.received(total) }
        case .erase(let id):
            let raised = try await client.resetProgress(id: id, session: session)
            if isCurrent(session) { store.update { $0.erased(id: id, epoch: raised) } }
        case .send(let batch, _):
            let answer = try await client.send(batch, session: session)
            guard isCurrent(session) else { return }
            switch answer {
            case .counted(let total):
                readSession = session
                store.update { $0.sent(batch.id, total: total) }
            case .reset(let epoch):
                Log.account.notice("Progress reset on another Mac: this Mac's batches are dropped")
                store.update { $0.refused(epoch: epoch) }
            }
        case .done:
            break
        }
    }

    private func isCurrent(_ session: String) -> Bool {
        Credentials.session == session
    }

    // MARK: - Ce Mac

    /// Le numéro du matériel (IOPlatformUUID) ; nil s'il ne se lit pas. Il ne sert qu'à reconnaître une copie : jamais
    /// envoyé, ni écrit tel quel.
    private static func hardwareNumber() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
    }

    private static func newSalt() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }
}
