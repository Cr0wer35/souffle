import Foundation
import Observation
import SouffleCore

/// Résilier, reprendre, rester à moitié prix, renoncer : demandé à notre serveur, qui le fait chez Stripe. Rien n'est dit
/// fait avant sa réponse, et redemander ne fait rien deux fois.
@MainActor
@Observable
final class LeavingModel {
    enum Sheet: Equatable {
        case stop
        case stopped
        case stayed
        case withdraw
        case withdrawn(Billing.Refund)
    }

    /// nil quand rien n'est ouvert.
    private(set) var sheet: Sheet?
    private(set) var isWorking = false
    private(set) var error: String?
    /// Facultative : un second clic la retire.
    private(set) var reason: LeavingReason?

    @ObservationIgnored private let billing: BillingModel
    @ObservationIgnored private let client: AccountClient

    init(billing: BillingModel, client: AccountClient = SouffleServer.accountClient()) {
        self.billing = billing
        self.client = client
    }

    func open(_ sheet: Sheet) {
        reason = nil
        error = nil
        self.sheet = sheet
    }

    func close() {
        sheet = nil
        error = nil
    }

    /// Une phrase d'une visite d'avant ne dit plus rien de vrai ; celle d'une feuille ouverte, si.
    func forgetError() {
        if sheet == nil { error = nil }
    }

    func choose(_ reason: LeavingReason) {
        self.reason = self.reason == reason ? nil : reason
    }

    // MARK: - Ce qui est demandé

    func stop() {
        let reason = reason
        ask(then: .stopped) { client, session throws(SouffleAPIError) in try await client.stop(reason, session: session) }
    }

    /// Depuis la feuille « C'est résilié » ou la ligne du compte : l'abonnement dit lui-même qu'il se renouvelle.
    func resume() {
        ask(then: nil) { client, session throws(SouffleAPIError) in try await client.resume(session: session) }
    }

    func stay() {
        ask(then: .stayed) { client, session throws(SouffleAPIError) in try await client.stay(session: session) }
    }

    func withdraw() {
        let reason = reason
        work { client, session throws(SouffleAPIError) in
            let done = try await client.withdraw(reason, session: session)
            // Une app face à un serveur d'avant ne lit pas `withdrawal` : l'argent y partait toujours aussitôt.
            let refund = done.billing.refund ?? Billing.Refund(state: "sent", cents: done.refundedCents, owedBy: Date())
            return (done.billing, .withdrawn(refund))
        }
    }

    private func ask(then sheet: Sheet?,
                     _ request: @escaping @Sendable (AccountClient, String) async throws(SouffleAPIError) -> Billing) {
        work { client, session throws(SouffleAPIError) in (try await request(client, session), sheet) }
    }

    private func work(_ request: @escaping @Sendable (AccountClient, String) async throws(SouffleAPIError) -> (Billing, Sheet?)) {
        guard !isWorking, let session = Credentials.session else { return }
        isWorking = true
        error = nil
        Task {
            do throws(SouffleAPIError) {
                let (read, next) = try await request(client, session)
                // Un autre compte a pu se connecter entre-temps.
                if Credentials.session == session {
                    await billing.adopt(read)
                    sheet = next
                }
            } catch {
                Log.account.error("Leaving request failed: \(error.rawValue, privacy: .public)")
                self.error = error.message
                // L'app n'était pas à jour : déjà fait ailleurs, ou trop tard.
                if [.noSubscription, .offerUnavailable, .withdrawClosed, .cardRefused].contains(error) { await billing.readAgain() }
            }
            isWorking = false
        }
    }

    // MARK: - Rendu des écrans

    /// Outil de développement (`--render-screens`).
    func showForRendering(_ sheet: Sheet?, reason: LeavingReason? = nil, error: String? = nil) {
        (self.sheet, self.reason, self.error) = (sheet, reason, error)
    }
}
