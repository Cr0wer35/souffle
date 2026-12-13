import Foundation
import SouffleCore
import os

/// Transcription d'une source de réunion par ElevenLabs Scribe en temps réel, découpée par détection de voix.
///
/// Une coupure n'arrête pas la réunion : jusqu'à 5 reconnexions, espacées de plus en plus. Les 10 dernières
/// secondes d'audio sont gardées et renvoyées à la nouvelle session ; l'assembleur écarte ce qui était déjà validé,
/// et ce qui est sorti de la fenêtre devient un trou. Une clé refusée ou un quota atteint arrêtent tout de suite.
struct ScribeLiveSession: MeetingTranscriber {
    let apiKey: String
    let languageCode: String?
    let keyterms: [String]

    private static let maximumReconnects = 5
    /// Après le dernier audio : le temps laissé au serveur pour valider et dater les derniers mots.
    private static let flushDelay: Duration = .seconds(4)
    /// Audio renvoyé après une reprise, en morceaux d'une seconde.
    private static let replayChunkBytes = 1_000 * ReplayBuffer.bytesPerMillisecond

    func outputs(audio: AsyncStream<Data>, source: TranscriptSource) -> AsyncThrowingStream<TranscriberOutput, Error> {
        AsyncThrowingStream { continuation in
            let feed = AudioFeed()
            let pump = Task {
                for await pcm in audio { feed.receive(pcm) }
                feed.finish()
            }
            let request = ElevenLabsRequest(purpose: .meeting(source), languageCode: languageCode, keyterms: keyterms)
            let run = Task {
                do {
                    try await Self.run(request: request.urlRequest(apiKey: apiKey), source: source, feed: feed,
                                       continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                pump.cancel()
                run.cancel()
            }
        }
    }

    // MARK: - Connexions successives

    private enum ConnectionEnd {
        /// L'audio est terminé (arrêt ou pause) et les derniers mots ont eu le temps d'arriver.
        case audioEnded
        case lost
    }

    private static func run(request: URLRequest, source: TranscriptSource, feed: AudioFeed,
                            continuation: AsyncThrowingStream<TranscriberOutput, Error>.Continuation) async throws {
        guard request.value(forHTTPHeaderField: "xi-api-key")?.isEmpty == false else { throw TranscriptionError.missingAPIKey }
        var failedAttempts = 0
        var lost = false
        while true {
            try Task.checkCancellation()
            let socket = URLSession.shared.webSocketTask(with: request)
            socket.resume()
            defer { socket.cancel(with: .normalClosure, reason: nil) }

            let end: ConnectionEnd
            do {
                do {
                    try await waitForSessionStart(socket)
                } catch let error as TranscriptionError {
                    throw error
                } catch {
                    // Poignée de main refusée : le code HTTP dit si la clé ou le quota sont en cause.
                    throw TranscriptionError.connection(status: (socket.response as? HTTPURLResponse)?.statusCode)
                }
                failedAttempts = 0
                let opened = feed.open()
                if lost {
                    continuation.yield(.sessionRestarted(offsetMs: opened.startMs))
                    Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) restored, \(opened.replay.count / ReplayBuffer.bytesPerMillisecond, privacy: .public) ms resent")
                    lost = false
                }
                end = try await stream(socket, opened: opened, feed: feed, continuation: continuation)
            } catch let error as TranscriptionError where error.endsTheMeeting {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                end = .lost
            }

            switch end {
            case .audioEnded:
                return
            case .lost:
                feed.close()
                if feed.hasEnded { return } // l'arrêt a coupé la connexion : rien à reprendre
                if !lost {
                    continuation.yield(.connectionLost(atMs: feed.endMs))
                    lost = true
                }
                failedAttempts += 1
                Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) lost, attempt \(failedAttempts, privacy: .public)")
                guard failedAttempts <= maximumReconnects else { throw TranscriptionError.unexpectedClose }
                try await Task.sleep(for: .seconds(1 << (failedAttempts - 1)))
            }
        }
    }

    private static func waitForSessionStart(_ socket: URLSessionWebSocketTask) async throws {
        while true {
            switch try ElevenLabsTranscriber.event(try await socket.receive()) {
            case .sessionStarted: return
            case .failure(let failure): throw reported(failure)
            default: continue
            }
        }
    }

    /// Une connexion ouverte : l'audio retenu d'abord, puis l'audio en direct ; les messages du serveur remontent,
    /// datés depuis le début de cette session.
    private static func stream(_ socket: URLSessionWebSocketTask, opened: AudioFeed.Opened, feed: AudioFeed,
                               continuation: AsyncThrowingStream<TranscriberOutput, Error>.Continuation) async throws -> ConnectionEnd {
        try await withThrowingTaskGroup(of: ConnectionEnd.self) { group in
            group.addTask {
                var offset = 0
                while offset < opened.replay.count {
                    let end = min(offset + replayChunkBytes, opened.replay.count)
                    try await socket.send(.string(ElevenLabsRequest.audioMessage(opened.replay.subdata(in: offset..<end), commit: false)))
                    offset = end
                }
                for await pcm in opened.live {
                    try await socket.send(.string(ElevenLabsRequest.audioMessage(pcm, commit: false)))
                }
                guard feed.hasEnded else { return .lost }
                try await socket.send(.string(ElevenLabsRequest.audioMessage(Data(), commit: true)))
                try await Task.sleep(for: flushDelay)
                return .audioEnded
            }
            group.addTask {
                while true {
                    let event = try ElevenLabsTranscriber.event(try await socket.receive())
                    switch event {
                    case .failure(let failure):
                        throw reported(failure)
                    case .sessionStarted, .partial, .ignored:
                        continue
                    case .committed, .committedWithTimestamps, .diarized:
                        continuation.yield(.event(event, sessionOffsetMs: opened.startMs, receivedAtMs: feed.endMs))
                    }
                }
            }
            defer { group.cancelAll() }
            do {
                return try await group.next() ?? .lost
            } catch let error as TranscriptionError where error.endsTheMeeting {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Le serveur ferme parfois dès le dernier commit : après l'arrêt, ce n'est pas une coupure.
                return feed.hasEnded ? .audioEnded : .lost
            }
        }
    }

    private static func reported(_ failure: ScribeFailure) -> TranscriptionError {
        if case .server(let type, _) = failure {
            Log.meetings.error("Transcription server message \(type, privacy: .public)")
        }
        return TranscriptionError(failure)
    }
}

private extension TranscriptionError {
    /// Rien ne sert de se reconnecter : la clé ou le compte ne le permettent pas.
    var endsTheMeeting: Bool {
        switch self {
        case .missingAPIKey, .keyRejected, .quotaReached: true
        case .connectionRefused, .server, .timedOut, .unexpectedClose: false
        }
    }
}

/// L'audio d'une source : retenu pour une reprise, et transmis à la connexion ouverte s'il y en a une.
/// Reçu sur la tâche qui lit la capture, lu par les connexions successives.
private final class AudioFeed: Sendable {
    struct Opened {
        /// Position, dans le flux, du premier audio envoyé à la session (audio retenu compris).
        let startMs: Int
        let replay: Data
        let live: AsyncStream<Data>
    }

    private struct State {
        var buffer = ReplayBuffer()
        var outbox: AsyncStream<Data>.Continuation?
        var ended = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var endMs: Int { state.withLock(\.buffer.endMs) }
    var hasEnded: Bool { state.withLock(\.ended) }

    func receive(_ pcm: Data) {
        state.withLock { state in
            state.buffer.append(pcm)
            state.outbox?.yield(pcm)
        }
    }

    func finish() {
        state.withLock { state in
            state.ended = true
            state.outbox?.finish()
            state.outbox = nil
        }
    }

    /// Pour une nouvelle connexion : l'audio retenu et, sans trou ni doublon, tout ce qui arrive ensuite.
    func open() -> Opened {
        let (live, outbox) = AsyncStream<Data>.makeStream()
        return state.withLock { state in
            let retained = state.buffer.retained
            if state.ended { outbox.finish() } else { state.outbox = outbox }
            return Opened(startMs: retained.startMs, replay: retained.pcm, live: live)
        }
    }

    func close() {
        state.withLock { state in
            state.outbox?.finish()
            state.outbox = nil
        }
    }
}
