import Foundation
import SouffleCore
import os

/// Transcription d'une source de réunion par ElevenLabs Scribe en temps réel, découpée par détection de voix.
///
/// Une coupure n'arrête pas la réunion : la session est rouverte, dix minutes durant s'il le faut. Les 20 dernières
/// secondes d'audio sont gardées et renvoyées à la nouvelle ; l'assembleur écarte ce qui était déjà validé, et ce qui
/// est sorti de la fenêtre devient un trou. Un réseau muet compte comme une coupure. Une clé refusée, un quota atteint ou
/// un essai terminé arrêtent tout de suite. Par le serveur de Souffle, chaque socket a son jeton ; un jeton épuisé n'est
/// pas une panne.
struct ScribeLiveSession: MeetingTranscriber {
    let connector: ScribeConnector
    let languageCode: String?
    let keyterms: [String]

    /// Au-delà, plus personne ne compte sur ces notes : la réunion se ferme, avec ce qu'elle a.
    private static let maximumOutage: Duration = .seconds(600)
    /// Une session tombée plus tôt n'a pas mis fin à la panne.
    private static let settledAfter: Duration = .seconds(10)
    private static let longestRetryDelay = 8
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
            let connection = Task {
                do {
                    try await run(request, source: source, feed: feed, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                pump.cancel()
                connection.cancel()
            }
        }
    }

    // MARK: - Connexions successives

    private struct Outage {
        let since = ContinuousClock.now
        var attempts = 0
    }

    private enum ConnectionEnd {
        /// L'audio est terminé (arrêt ou pause) et les derniers mots ont eu le temps d'arriver.
        case audioEnded
        case lost
        /// Fermée par la limite de son jeton : la suivante prend la suite aussitôt.
        case tokenUsedUp
    }

    private func run(_ request: ElevenLabsRequest, source: TranscriptSource, feed: AudioFeed,
                     continuation: AsyncThrowingStream<TranscriberOutput, Error>.Continuation) async throws {
        var outage: Outage?
        var lostAtMs: Int?
        while true {
            try Task.checkCancellation()
            let end: ConnectionEnd
            let progress = OSAllocatedUnfairLock<TranscribedPosition?>(initialState: nil)
            let openedAt = ContinuousClock.now
            let missingFromMs = lostAtMs
            do {
                end = try await connector.withSocket(request) { socket in
                    let opened = feed.open()
                    if let missingFromMs {
                        continuation.yield(.sessionRestarted(offsetMs: opened.startMs))
                        Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) restored, \(opened.replay.count / ReplayBuffer.bytesPerMillisecond, privacy: .public) ms resent, \(max(0, opened.startMs - missingFromMs), privacy: .public) ms missing")
                    }
                    progress.withLock { $0 = TranscribedPosition(startMs: opened.startMs, pendingFromMs: missingFromMs) }
                    let end = try await Self.stream(socket, opened: opened, feed: feed, progress: progress, continuation: continuation)
                    return end == .lost && socket.usedUpItsToken ? .tokenUsedUp : end
                }
            } catch let error as TranscriptionError where error.endsTheMeeting {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                end = .lost
            }
            if end == .audioEnded { return }

            feed.close()
            // Jamais ouverte, la session n'a rien changé à ce qui manque : tout, pour la toute première.
            if lostAtMs == nil || progress.withLock({ $0 != nil }) {
                lostAtMs = progress.withLock { $0?.lostAtMs } ?? 0
                continuation.yield(.connectionLost(atMs: lostAtMs ?? 0))
            }
            if end == .tokenUsedUp {
                Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) token used up, opening another")
                outage = nil
                continue
            }
            if progress.withLock({ $0 != nil }), openedAt.duration(to: .now) > Self.settledAfter { outage = nil }
            var current = outage ?? Outage()
            let delay = min(1 << current.attempts, Self.longestRetryDelay)
            current.attempts += 1
            outage = current
            Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) lost, attempt \(current.attempts, privacy: .public)")
            guard current.since.duration(to: .now) < Self.maximumOutage else { throw TranscriptionError.unexpectedClose }
            try await Task.sleep(for: .seconds(delay))
        }
    }

    /// Une connexion ouverte : l'audio retenu d'abord, puis l'audio en direct ; les messages du serveur remontent,
    /// datés depuis le début de cette session.
    private static func stream(_ socket: ScribeSocket, opened: AudioFeed.Opened, feed: AudioFeed,
                               progress: OSAllocatedUnfairLock<TranscribedPosition?>,
                               continuation: AsyncThrowingStream<TranscriberOutput, Error>.Continuation) async throws -> ConnectionEnd {
        try await withThrowingTaskGroup(of: ConnectionEnd.self) { group in
            group.addTask {
                var offset = 0
                while offset < opened.replay.count {
                    let end = min(offset + replayChunkBytes, opened.replay.count)
                    try await socket.send(opened.replay.subdata(in: offset..<end))
                    offset = end
                }
                for await pcm in opened.live { try await socket.send(pcm) }
                guard feed.hasEnded else { return .lost }
                try await socket.send(Data(), commit: true)
                try await Task.sleep(for: flushDelay)
                return .audioEnded
            }
            group.addTask {
                while true {
                    let event = try await socket.receive()
                    progress.withLock { $0?.confirm(untilMs: opened.startMs + socket.confirmedMs); $0?.apply(event) }
                    switch event {
                    case .sessionStarted, .partial, .ignored, .failure:
                        continue
                    case .committed, .committedWithTimestamps, .diarized:
                        continuation.yield(.event(event, sessionOffsetMs: opened.startMs, receivedAtMs: feed.endMs))
                    }
                }
            }
            group.addTask {
                try await socket.waitForSilence()
                Log.meetings.notice("Transcription silent, reopening")
                return .lost
            }
            defer {
                progress.withLock { $0?.confirm(untilMs: opened.startMs + socket.confirmedMs) }
                group.cancelAll()
            }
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
