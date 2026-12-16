import Foundation
import SouffleCore
import os

/// ElevenLabs Scribe Live, WebSocket temps réel, commit manuel à la fin de la dictée.
/// Doc : https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
struct ElevenLabsTranscriber: StreamingTranscriber {
    let connector: ScribeConnector
    /// Code langue ISO (« fr », « en »…) ; nil = détection automatique.
    let languageCode: String?
    /// Mots du dictionnaire personnel vers lesquels orienter la transcription (facturés en plus s'il y en a).
    var keyterms: [String] = []
    /// Retirer hésitations et faux départs côté ElevenLabs, quand Claude ne repasse pas derrière.
    var removesFillers = false
    var modelID = "scribe_v3_live"
    var finalTimeout: Duration = .seconds(10)
    /// Le jeton du socket est presque épuisé (quota du jour, 10 minutes au plus) : la dictée doit finir maintenant,
    /// sinon ce qui a été dit serait perdu.
    var onTokenNearlyUsedUp: @Sendable () -> Void = {}

    func transcribe(audio: AsyncStream<Data>) async throws -> String {
        let request = ElevenLabsRequest(purpose: .dictation, languageCode: languageCode, keyterms: keyterms,
                                        removesFillers: removesFillers, modelID: modelID)
        for tries in 0... {
            let hasStarted = OSAllocatedUnfairLock(initialState: false)
            do {
                return try await transcribe(audio, request, onStart: { hasStarted.withLock { $0 = true } })
            } catch let error as TranscriptionError {
                // Rien n'a encore été lu de l'audio : la session suivante l'aura en entier.
                guard !hasStarted.withLock({ $0 }), let delay = error.retryDelay(after: tries) else { throw error }
                Log.dictation.notice("Transcription busy, asked again in \(delay / .milliseconds(1), privacy: .public) ms")
                try await Task.sleep(for: delay)
            }
        }
        throw TranscriptionError.busy
    }

    private func transcribe(_ audio: AsyncStream<Data>, _ request: ElevenLabsRequest, onStart: @Sendable () -> Void) async throws -> String {
        try await connector.withSocket(request) { socket in
            onStart()
            // Une coupure réseau en pleine dictée remonte en erreur système brute : on la ramène à un message court.
            do {
                return try await transcribe(audio, through: socket)
            } catch let error as TranscriptionError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                Log.dictation.error("Transcription connection lost: \(error.localizedDescription, privacy: .public)")
                throw TranscriptionError.unexpectedClose
            }
        }
    }

    private func transcribe(_ audio: AsyncStream<Data>, through socket: ScribeSocket) async throws -> String {
        let commitSent = OSAllocatedUnfairLock(initialState: false)
        return try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask {
                for await pcm in audio { try await socket.send(pcm) }
                try await socket.send(Data(), commit: true)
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
            if let token = socket.token {
                group.addTask { [onTokenNearlyUsedUp] in
                    try await Task.sleep(for: token.dictationLimit)
                    if !commitSent.withLock({ $0 }) { onTokenNearlyUsedUp() }
                    return nil
                }
            }

            while let result = try await group.next() {
                if let text = result {
                    group.cancelAll()
                    return text
                }
            }
            throw TranscriptionError.unexpectedClose
        }
    }

    private static func receiveFinalTranscript(
        _ socket: ScribeSocket,
        commitSent: OSAllocatedUnfairLock<Bool>
    ) async throws -> String? {
        var committed: [String] = []
        while true {
            guard case .committed(let text, _) = try await socket.receive() else { continue }
            if !text.isEmpty { committed.append(text) }
            if commitSent.withLock({ $0 }) {
                return committed.joined(separator: " ")
            }
        }
    }
}
