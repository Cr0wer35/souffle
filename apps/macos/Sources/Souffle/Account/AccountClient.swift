import Foundation
import SouffleCore

/// Les appels du compte au serveur de Souffle.
struct AccountClient: Sendable {
    let server: SouffleAPIClient
    /// Nom de ce Mac, montré dans la liste des appareils du compte.
    let deviceName: String

    private var api: SouffleAPIRequest { server.api }

    /// `POST /v1/auth/link` : un lien et un code partent vers cette adresse.
    func requestLink(email: String) async throws(SouffleAPIError) -> SignInLinkResponse {
        let body = try server.encode(SignInLinkRequest(email: email, deviceName: deviceName))
        return try server.decode(SignInLinkResponse.self, from: await server.send(api.urlRequest(.post, "v1/auth/link", body: body)))
    }

    /// `POST /v1/auth/session` : échange le lien ou le code contre une session.
    func openSession(_ proof: SignInProof) async throws(SouffleAPIError) -> SessionResponse {
        let body = try server.encode(SessionRequest(proof: proof, deviceName: deviceName, appVersion: api.appVersion))
        return try server.decode(SessionResponse.self, from: await server.send(api.urlRequest(.post, "v1/auth/session", body: body)))
    }

    /// `GET /v1/me`.
    func account(session: String) async throws(SouffleAPIError) -> Account {
        try server.decode(Account.self, from: await server.send(api.urlRequest(.get, "v1/me", session: session)))
    }

    /// `PUT /v1/me/source` : « Comment avez-vous connu Souffle ? », qui remplace la réponse d'avant.
    func tell(_ answer: HeardFrom, session: String) async throws(SouffleAPIError) {
        let body = try server.encode(answer)
        try await server.send(api.urlRequest(.put, "v1/me/source", session: session, body: body))
    }

    /// `GET /v1/billing`.
    func billing(session: String) async throws(SouffleAPIError) -> Billing {
        try server.decode(Billing.self, from: await server.send(api.urlRequest(.get, "v1/billing", session: session)))
    }

    /// `POST /v1/billing/checkout` : la page de paiement. Plusieurs appels à Stripe derrière : le délai est plus long.
    func checkout(_ offer: Offer, session: String) async throws(SouffleAPIError) -> StripePage {
        let body = try server.encode(CheckoutRequest(offer: offer))
        let request = api.urlRequest(.post, "v1/billing/checkout", session: session, body: body, timeout: 45)
        return try server.decode(StripePage.self, from: await server.send(request))
    }

    /// `POST /v1/billing/portal` : la carte et les factures, chez Stripe.
    func portal(session: String) async throws(SouffleAPIError) -> StripePage {
        let request = api.urlRequest(.post, "v1/billing/portal", session: session, timeout: 30)
        return try server.decode(StripePage.self, from: await server.send(request))
    }

    /// `POST /v1/billing/stop` : l'abonnement va au bout de ce qui est payé, puis s'arrête.
    func stop(_ reason: LeavingReason?, session: String) async throws(SouffleAPIError) -> Billing {
        try server.decode(Billing.self, from: await leave("stop", session, body: try server.encode(LeavingRequest(reason: reason))))
    }

    /// `POST /v1/billing/resume` : il se renouvelle de nouveau.
    func resume(session: String) async throws(SouffleAPIError) -> Billing {
        try server.decode(Billing.self, from: await leave("resume", session))
    }

    /// `POST /v1/billing/stay` : deux mois à moitié prix.
    func stay(session: String) async throws(SouffleAPIError) -> Billing {
        try server.decode(Billing.self, from: await leave("stay", session))
    }

    /// `POST /v1/billing/withdraw` : dans les 14 jours d'un achat, tout est remboursé. Redemandé, rien n'est rendu deux fois.
    func withdraw(_ reason: LeavingReason?, session: String) async throws(SouffleAPIError) -> Withdrawal {
        let body = try server.encode(LeavingRequest(reason: reason))
        return try server.decode(Withdrawal.self, from: await leave("withdraw", session, body: body))
    }

    /// Plusieurs appels à Stripe derrière : le délai est plus long.
    private func leave(_ action: String, _ session: String, body: Data? = nil) async throws(SouffleAPIError) -> Data {
        try await server.send(api.urlRequest(.post, "v1/billing/\(action)", session: session, body: body, timeout: 60))
    }

    // MARK: - Progression

    /// `GET /v1/me/progress` : le total du compte, tous Mac réunis.
    func progress(session: String) async throws(SouffleAPIError) -> ProgressTotal {
        try server.decode(ProgressTotal.self, from: await server.send(api.urlRequest(.get, "v1/me/progress", session: session)))
    }

    /// `POST /v1/me/progress/batches` : un lot déjà reçu n'est pas compté deux fois ; un lot d'avant la dernière remise à
    /// zéro est refusé avec le numéro du compte.
    func send(_ batch: ProgressBatchBody, session: String) async throws(SouffleAPIError) -> ProgressSent {
        let request = api.urlRequest(.post, "v1/me/progress/batches", session: session, body: try server.encode(batch))
        let (status, body) = try await server.exchange(request)
        return try ProgressSent.read(status: status, body: body)
    }

    /// `DELETE /v1/me/progress` : le total du compte est vidé, sur tous ses Mac. `id` : tiré à la remise à zéro, le même
    /// à chaque nouvel essai ; le serveur n'efface qu'une fois pour un même identifiant. Rend le numéro du compte.
    func resetProgress(id: UUID, session: String) async throws(SouffleAPIError) -> Int {
        let body = try server.encode(ProgressReset(id: id))
        let request = api.urlRequest(.delete, "v1/me/progress", session: session, body: body)
        return try server.decode(ProgressEpoch.self, from: await server.send(request)).epoch
    }

    /// `DELETE /v1/session` : cette session ne vaut plus rien côté serveur.
    func signOut(session: String) async throws(SouffleAPIError) {
        try await server.send(api.urlRequest(.delete, "v1/session", session: session))
    }

    /// `DELETE /v1/me` : le compte et toutes ses sessions sont effacés ; le serveur garde une empreinte de l'adresse.
    func deleteAccount(session: String) async throws(SouffleAPIError) {
        // Un abonnement est arrêté chez Stripe avant.
        try await server.send(api.urlRequest(.delete, "v1/me", session: session, timeout: 45))
    }
}

/// `{id}` : le corps de `DELETE /v1/me/progress`.
private struct ProgressReset: Encodable {
    let id: UUID
}

/// `{epoch}` : la réponse de `DELETE /v1/me/progress`.
private struct ProgressEpoch: Decodable {
    let epoch: Int
}
