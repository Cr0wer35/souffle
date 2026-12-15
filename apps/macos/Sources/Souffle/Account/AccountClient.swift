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

    /// `POST /v1/billing/portal` : la carte, les factures et l'arrêt, chez Stripe.
    func portal(session: String) async throws(SouffleAPIError) -> StripePage {
        let request = api.urlRequest(.post, "v1/billing/portal", session: session, timeout: 30)
        return try server.decode(StripePage.self, from: await server.send(request))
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
