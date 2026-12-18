import Foundation
import SouffleCore

/// Envoie les requêtes au serveur de Souffle, toutes construites par `SouffleAPIRequest`, pour le compte comme pour la
/// transcription. Chaque échec sort en `SouffleAPIError` : l'appelant n'a qu'un type d'erreur à dire.
/// Ne journalise rien : ni adresse, ni jeton, ni code ne doivent y passer.
struct SouffleAPIClient: Sendable {
    let api: SouffleAPIRequest
    var transport: URLSession = .shared

    @discardableResult
    func send(_ request: URLRequest) async throws(SouffleAPIError) -> Data {
        let (status, data) = try await exchange(request)
        guard (200..<300).contains(status) else { throw SouffleAPIError(status: status, body: data) }
        return data
    }

    /// Le statut et le corps, refus compris, pour qui doit lire un refus (`ProgressSent`) ; seul le réseau échoue ici.
    func exchange(_ request: URLRequest) async throws(SouffleAPIError) -> (status: Int, body: Data) {
        do {
            let (data, response) = try await transport.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch let error as URLError {
            throw SouffleAPIError(error)
        } catch {
            throw .offline
        }
    }

    func encode(_ value: some Encodable) throws(SouffleAPIError) -> Data {
        do { return try SouffleAPIRequest.encode(value) } catch { throw .internal }
    }

    /// Une réponse réussie mais illisible vient de notre serveur : erreur de notre côté.
    func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws(SouffleAPIError) -> Value {
        do { return try SouffleAPIRequest.decode(type, from: data) } catch { throw .internal }
    }
}

extension SouffleAPIClient: TranscriptionTokenServer {
    /// Une dictée attend ce jeton : au-delà, la pastille dit que le serveur est injoignable.
    private static let dictationTimeout: TimeInterval = 3

    func mint(_ needs: TranscriptionNeeds, id: UUID, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        let body = try encode(TranscriptionTokenRequest(needs, tokenId: id))
        let timeout = needs.purpose == .dictation ? Self.dictationTimeout : 15
        return try TranscriptionToken.read(await send(
            api.urlRequest(.post, "v1/transcription/token", session: session, body: body, timeout: timeout)
        ))
    }

    func report(_ usage: TranscriptionUsage, session: String) async throws(SouffleAPIError) {
        let body = try encode(usage)
        try await send(api.urlRequest(.post, "v1/transcription/usage", session: session, body: body, timeout: Self.dictationTimeout))
    }
}
