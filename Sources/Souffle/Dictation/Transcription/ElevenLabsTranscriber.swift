import Foundation
import os

/// ElevenLabs Scribe Live, WebSocket temps réel, commit manuel à la fin de la dictée.
/// Doc : https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
struct ElevenLabsTranscriber: StreamingTranscriber {
    let apiKey: String
    /// Code langue ISO (« fr », « en »…) ; nil = détection automatique.
    let languageCode: String?
    /// Mots du dictionnaire personnel vers lesquels orienter la transcription (facturés en plus s'il y en a).
    var keyterms: [String] = []
    /// Retirer hésitations et faux départs côté ElevenLabs, quand Claude ne repasse pas derrière.
    var removesFillers = false
    var modelID = "scribe_v3_live"
    var finalTimeout: Duration = .seconds(10)

    func transcribe(audio: AsyncStream<Data>) async throws -> String {
        guard !apiKey.isEmpty else { throw TranscriptionError.missingAPIKey }

        let socket = URLSession.shared.webSocketTask(with: makeRequest())
        socket.resume()
        defer { socket.cancel(with: .normalClosure, reason: nil) }

        do {
            try await waitForSessionStart(socket)
        } catch let error as TranscriptionError {
            throw error
        } catch {
            // Poignée de main refusée : le code HTTP dit pourquoi (clé, quota…), le message système non.
            let status = (socket.response as? HTTPURLResponse)?.statusCode
            Log.dictation.error("Transcription connection failed, HTTP \(status ?? 0, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw TranscriptionError.connection(status: status)
        }

        // Une coupure réseau en pleine dictée remonte en erreur système brute : on la ramène à un message court.
        do {
            let commitSent = OSAllocatedUnfairLock(initialState: false)
            return try await withThrowingTaskGroup(of: String?.self) { group in
                group.addTask {
                    for await pcm in audio {
                        try await socket.send(.string(Self.chunkMessage(pcm, commit: false)))
                    }
                    try await socket.send(.string(Self.chunkMessage(Data(), commit: true)))
                    commitSent.withLock { $0 = true }
                    return nil
                }
                group.addTask {
                    try await Self.receiveFinalTranscript(socket, commitSent: commitSent)
                }
                group.addTask { [finalTimeout] in
                    // Le délai ne court qu'une fois le commit envoyé : la dictée peut durer.
                    while !commitSent.withLock({ $0 }) {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    try await Task.sleep(for: finalTimeout)
                    throw TranscriptionError.timedOut
                }

                while let result = try await group.next() {
                    if let text = result {
                        group.cancelAll()
                        return text
                    }
                }
                throw TranscriptionError.unexpectedClose
            }
        } catch let error as TranscriptionError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Log.dictation.error("Transcription connection lost: \(error.localizedDescription, privacy: .public)")
            throw TranscriptionError.unexpectedClose
        }
    }

    private func makeRequest() -> URLRequest {
        var components = URLComponents(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
        var items = [
            URLQueryItem(name: "model_id", value: modelID),
            URLQueryItem(name: "audio_format", value: "pcm_16000"),
        ]
        if let languageCode {
            items.append(URLQueryItem(name: "language_code", value: languageCode))
        }
        items += keyterms.map { URLQueryItem(name: "keyterms", value: $0) }
        if removesFillers {
            items.append(URLQueryItem(name: "no_verbatim", value: "true"))
        }
        components.queryItems = items
        // URLComponents laisse « + » tel quel ; côté serveur il se lit comme une espace (« C++ » → « C  »).
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: components.url!)
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        return request
    }

    private func waitForSessionStart(_ socket: URLSessionWebSocketTask) async throws {
        while true {
            let message = try Self.decode(try await socket.receive())
            switch message.type {
            case "session_started": return
            default: if let failure = Self.failure(for: message) { throw failure }
            }
        }
    }

    private static func receiveFinalTranscript(
        _ socket: URLSessionWebSocketTask,
        commitSent: OSAllocatedUnfairLock<Bool>
    ) async throws -> String? {
        var committed: [String] = []
        while true {
            let message = try decode(try await socket.receive())
            switch message.type {
            case "committed_transcript":
                if let text = message.text, !text.isEmpty { committed.append(text) }
                if commitSent.withLock({ $0 }) {
                    return committed.joined(separator: " ")
                }
            default:
                if let failure = failure(for: message) { throw failure }
            }
        }
    }

    /// ElevenLabs signale ses refus par un message avant de fermer la connexion (pas par un code HTTP) :
    /// on en tire le message court affiché à l'utilisateur. `nil` pour un message normal.
    private static func failure(for message: ServerMessage) -> TranscriptionError? {
        switch message.type {
        case "auth_error":
            return .keyRejected
        case "quota_exceeded", "rate_limited":
            return .quotaReached
        case let type where type.hasSuffix("_error") || type == "unaccepted_terms" || type.hasSuffix("_limit_exceeded"):
            Log.dictation.error("Transcription server message \(type, privacy: .public): \(message.errorText, privacy: .public)")
            return .server(type)
        default:
            return nil
        }
    }

    private static func chunkMessage(_ pcm: Data, commit: Bool) -> String {
        let payload: [String: Any] = [
            "message_type": "input_audio_chunk",
            "audio_base_64": pcm.base64EncodedString(),
            "commit": commit,
            "sample_rate": 16_000,
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return String(decoding: data, as: UTF8.self)
    }

    private struct ServerMessage {
        let type: String
        let text: String?
        let raw: [String: Any]

        var errorText: String {
            (raw["error"] as? String) ?? (raw["message"] as? String) ?? type
        }
    }

    private static func decode(_ message: URLSessionWebSocketTask.Message) throws -> ServerMessage {
        let data: Data
        switch message {
        case .string(let string): data = Data(string.utf8)
        case .data(let bytes): data = bytes
        @unknown default: throw TranscriptionError.unexpectedClose
        }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return ServerMessage(
            type: object["message_type"] as? String ?? "",
            text: object["text"] as? String,
            raw: object
        )
    }
}
