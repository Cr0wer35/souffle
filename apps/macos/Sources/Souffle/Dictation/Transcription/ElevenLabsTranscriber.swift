import Foundation
import SouffleCore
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
            switch try Self.event(try await socket.receive()) {
            case .sessionStarted: return
            case .failure(let failure): throw Self.reported(failure)
            default: continue
            }
        }
    }

    private static func receiveFinalTranscript(
        _ socket: URLSessionWebSocketTask,
        commitSent: OSAllocatedUnfairLock<Bool>
    ) async throws -> String? {
        var committed: [String] = []
        while true {
            switch try event(try await socket.receive()) {
            case .committed(let text, _):
                if !text.isEmpty { committed.append(text) }
                if commitSent.withLock({ $0 }) {
                    return committed.joined(separator: " ")
                }
            case .failure(let failure):
                throw reported(failure)
            default:
                continue
            }
        }
    }

    /// ElevenLabs signale ses refus par un message avant de fermer la connexion (pas par un code HTTP) :
    /// le message court affiché à l'utilisateur, le détail d'une erreur du serveur dans les journaux.
    private static func reported(_ failure: ScribeFailure) -> TranscriptionError {
        if case .server(let type, let message) = failure {
            Log.dictation.error("Transcription server message \(type, privacy: .public): \(message, privacy: .public)")
        }
        return TranscriptionError(failure)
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

    private static func event(_ message: URLSessionWebSocketTask.Message) throws -> ScribeEvent {
        switch message {
        case .string(let string): ScribeEventDecoder.decode(Data(string.utf8))
        case .data(let bytes): ScribeEventDecoder.decode(bytes)
        @unknown default: throw TranscriptionError.unexpectedClose
        }
    }
}
