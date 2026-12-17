import Foundation
import SouffleCore

/// Ce que fait le serveur de Souffle pour un socket, avec la clé tapée : un jeton demandé à ElevenLabs
/// (`apps/api/src/relay/elevenlabs.rs`), et les réglages que le serveur donne à l'app (`apps/api/fixtures/scribe_session/cases.json`).
struct OwnKeyTokens: TranscriptionTokenServer {
    let apiKey: String

    private static let maxSeconds = 1800

    func mint(_ needs: TranscriptionNeeds, id: UUID, session: String) async throws(SouffleAPIError) -> TranscriptionToken {
        do {
            let answer: [String: Any] = ["token_id": id.uuidString, "token": try await token(), "max_seconds": Self.maxSeconds,
                                         "settings": try Self.settings(for: TranscriptionTokenRequest(needs, tokenId: id))]
            return try SouffleAPIRequest.decode(TranscriptionToken.self, from: JSONSerialization.data(withJSONObject: answer))
        } catch {
            fail("Pas de jeton pour la transcription en direct : \(error.localizedDescription)")
        }
    }

    func report(_ usage: TranscriptionUsage, session: String) async throws(SouffleAPIError) {}

    private func token() async throws -> String {
        struct Minted: Decodable { let token: String }
        let host = ProcessInfo.processInfo.environment["BENCH_AFTER"] ?? "https://api.elevenlabs.io"
        var request = URLRequest(url: URL(string: host + "/v1/single-use-token/realtime_scribe?max_session_duration_seconds=\(Self.maxSeconds)")!)
        request.httpMethod = "POST"
        request.httpBody = Data()
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { fail("ElevenLabs a refusé un jeton (\(status))") }
        return try JSONDecoder().decode(Minted.self, from: data).token
    }

    private static func settings(for request: TranscriptionTokenRequest) throws -> Any {
        let wanted = try JSONSerialization.jsonObject(with: SouffleAPIRequest.encode(request)) as? [String: Any]
        let file = URL(filePath: ProcessInfo.processInfo.environment["SCRIBE_SETTINGS"]!)
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]] ?? []
        let found = cases.first { one in
            ["purpose", "language", "removes_fillers"].allSatisfy { one[$0] as? NSObject == wanted?[$0] as? NSObject }
        }
        guard let settings = found?["settings"] else { fail("Aucun réglage du serveur pour ce socket") }
        return settings
    }
}
