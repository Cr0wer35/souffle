import Foundation
import SouffleCore

/// Les appels du compte au serveur de Souffle, tous construits par `SouffleAPIRequest`.
/// Chaque échec sort en `SouffleAPIError` : l'appelant n'a qu'un type d'erreur à dire.
/// Ne journalise rien : ni adresse, ni jeton, ni code ne doivent y passer.
struct AccountClient: Sendable {
    let api: SouffleAPIRequest
    /// Nom de ce Mac, montré dans la liste des appareils du compte.
    let deviceName: String
    var transport: URLSession = .shared

    /// `POST /v1/auth/link` : un lien et un code partent vers cette adresse.
    func requestLink(email: String) async throws(SouffleAPIError) {
        let body = try encode(SignInLinkRequest(email: email, deviceName: deviceName))
        _ = try await send(api.urlRequest(.post, "v1/auth/link", body: body))
    }

    /// `POST /v1/auth/session` : échange le lien ou le code contre une session.
    func openSession(_ proof: SignInProof) async throws(SouffleAPIError) -> SessionResponse {
        let body = try encode(SessionRequest(proof: proof, deviceName: deviceName, appVersion: api.appVersion))
        return try decode(SessionResponse.self, from: await send(api.urlRequest(.post, "v1/auth/session", body: body)))
    }

    /// `GET /v1/me`.
    func account(session: String) async throws(SouffleAPIError) -> Account {
        try decode(Account.self, from: await send(api.urlRequest(.get, "v1/me", session: session)))
    }

    /// `DELETE /v1/session` : cette session ne vaut plus rien côté serveur.
    func signOut(session: String) async throws(SouffleAPIError) {
        _ = try await send(api.urlRequest(.delete, "v1/session", session: session))
    }

    /// `DELETE /v1/me` : le compte et toutes ses sessions sont effacés.
    func deleteAccount(session: String) async throws(SouffleAPIError) {
        _ = try await send(api.urlRequest(.delete, "v1/me", session: session))
    }

    // MARK: - Transport

    private func send(_ request: URLRequest) async throws(SouffleAPIError) -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch let error as URLError {
            throw SouffleAPIError(error)
        } catch {
            throw .offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw SouffleAPIError(status: status, body: data) }
        return data
    }

    private func encode(_ value: some Encodable) throws(SouffleAPIError) -> Data {
        do { return try SouffleAPIRequest.encode(value) } catch { throw .internal }
    }

    /// Une réponse réussie mais illisible vient de notre serveur : erreur de notre côté.
    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws(SouffleAPIError) -> Value {
        do { return try SouffleAPIRequest.decode(type, from: data) } catch { throw .internal }
    }
}
