import Foundation
import SouffleCore
import os

/// Transcription d'une source de réunion par ElevenLabs Scribe en temps réel, découpée par détection de voix.
///
/// Une coupure n'arrête pas la réunion : la session est rouverte, dix minutes durant s'il le faut. Les 20 dernières
/// secondes d'audio sont gardées et renvoyées à la nouvelle ; l'assembleur écarte ce qui était déjà validé, et ce qui
/// est sorti de la fenêtre devient un trou. Un réseau muet compte comme une coupure. Une clé refusée, un quota atteint ou
/// une semaine gratuite utilisée arrêtent tout de suite. Par le serveur de Souffle, chaque socket a son jeton ; un jeton
/// épuisé n'est pas une panne.
///
/// Ce qui est écrit est annoncé au fur et à mesure (`settled`). L'audio fini (arrêt, pause, casque changé), le flux ne lève
/// plus d'erreur : il rend ses derniers mots et le dit (`ended`), ou se tait, et ce qui manque est un trou.
struct ScribeLiveSession: MeetingTranscriber {
    let connector: ScribeConnector
    let languageCode: String?
    let keyterms: [String]

    /// Au-delà, plus personne ne compte sur ces notes : la réunion se ferme, avec ce qu'elle a. Le temps où le Mac dort ne
    /// compte pas : au réveil, le Wi-Fi n'est pas encore revenu.
    private static let maximumOutage: Duration = .seconds(600)
    /// Une demande refusée telle quelle (dictionnaire, requête) : le temps d'écarter un incident.
    private static let maximumRefusal: Duration = .seconds(30)
    /// Une session tombée plus tôt n'a pas mis fin à la panne.
    private static let settledAfter: Duration = .seconds(10)
    /// Une session tombée plus tôt ne rend pas les essais suivants immédiats : chacun prend un jeton à la journée.
    private static let steadyAfter: Duration = .seconds(60)
    /// Audio renvoyé après une reprise, en morceaux d'une seconde, confirmés par blocs.
    private static let replayChunkBytes = 1_000 * ReplayBuffer.bytesPerMillisecond
    private static let replayBlockChunks = 5

    private typealias Output = AsyncThrowingStream<TranscriberOutput, Error>.Continuation

    func outputs(audio: AsyncStream<Data>, source: TranscriptSource) -> AsyncThrowingStream<TranscriberOutput, Error> {
        AsyncThrowingStream { output in
            let feed = AudioFeed()
            let pump = Task {
                for await pcm in audio { feed.receive(pcm) }
                feed.finish()
            }
            let request = ElevenLabsRequest(purpose: .meeting(source), languageCode: languageCode, keyterms: keyterms)
            let stream = UUID()
            let connection = Task {
                do {
                    try await run(request, stream: stream, source: source, feed: feed, output: output)
                    output.finish()
                } catch {
                    output.finish(throwing: error)
                }
                await connector.leave(stream)
            }
            output.onTermination = { _ in
                pump.cancel()
                connection.cancel()
            }
        }
    }

    // MARK: - Connexions successives

    private struct Outage {
        let since = SuspendingClock.now
        var refusedSince: SuspendingClock.Instant?
        var pace = RetryPace()
        var hurried = false

        var isOver: Bool {
            since.duration(to: .now) >= maximumOutage || refusedSince.map { $0.duration(to: .now) >= maximumRefusal } ?? false
        }
    }

    private enum ConnectionEnd {
        /// L'audio est fini et tout ce qui a été dit est écrit.
        case complete
        case lost
        /// L'audio est fini et reçu, mais ses derniers mots ne viennent pas.
        case unanswered
        /// Fermée par la limite de son jeton : la suivante prend la suite aussitôt.
        case tokenUsedUp
    }

    private func run(_ request: ElevenLabsRequest, stream: UUID, source: TranscriptSource, feed: AudioFeed,
                     output: Output) async throws {
        let ledger = Ledger(output, source: source)
        var outage: Outage?
        var hasOpened = false, isDown = false, unanswered = 0
        // Tout est parfois déjà écrit quand l'audio finit pendant une coupure, ou quand la connexion tombe après lui.
        var isComplete: Bool { feed.hasEnded && ledger.position.isSettled(endMs: feed.endMs) }
        while !isComplete {
            try Task.checkCancellation()
            var end = ConnectionEnd.lost
            var failure: TranscriptionError?
            var openedAt: ContinuousClock.Instant?
            do {
                end = try await connector.withSocket(request, stream: stream) { socket in
                    openedAt = .now
                    let opened = feed.open()
                    if hasOpened || isDown {
                        // Le son du Mac commence parfois deux secondes après la plage : ce retard n'est pas un trou.
                        output.yield(.settled(untilMs: ledger.position.ms))
                        output.yield(.sessionRestarted(offsetMs: opened.startMs))
                        Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) restored, \(opened.replay.count / ReplayBuffer.bytesPerMillisecond, privacy: .public) ms resent, \(max(0, opened.startMs - ledger.position.ms), privacy: .public) ms missing")
                    }
                    (hasOpened, isDown) = (true, false)
                    ledger.update { $0.opened(atMs: opened.startMs) }
                    let end = try await Self.stream(socket, opened: opened, feed: feed, ledger: ledger, output: output)
                    return end == .lost && socket.usedUpItsToken ? .tokenUsedUp : end
                }
            } catch let error as TranscriptionError {
                // Après la fin de l'audio, la réunion continue sans ce flux : c'est la session suivante qui dira le refus.
                if error.endsTheMeeting { if feed.hasEnded { return } else { throw error } }
                failure = error
            } catch is CancellationError {
                throw CancellationError()
            } catch {}
            feed.close()
            // Une capture muette n'a rien à envoyer : ElevenLabs ferme après 15 s, et rouvrir prendrait un jeton pour rien.
            try await feed.waitForSound()
            if isComplete { break }
            if end == .unanswered { unanswered += 1 }
            // Deux fois tout l'audio reçu sans ses mots : une troisième n'y changerait rien.
            if unanswered == 2 { return }
            // Une fois par demi-heure, sans rien perdre : ce n'est une coupure que si le socket suivant ne s'ouvre pas.
            if end == .tokenUsedUp {
                Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) token used up, opening another")
                outage = nil
                continue
            }
            if !isDown { output.yield(.connectionLost) }
            isDown = true
            let held = openedAt.map { $0.duration(to: .now) } ?? .zero
            var current = outage ?? Outage()
            if held > Self.settledAfter, !feed.hasEnded {
                var pace = held > Self.steadyAfter ? RetryPace() : current.pace
                pace.brieflyOpened()
                current = Outage(pace: pace)
            }
            current.refusedSince = failure?.isRefusal == true ? current.refusedSince ?? .now : nil
            guard !current.isOver else {
                if feed.hasEnded { return }
                throw failure ?? TranscriptionError.unexpectedClose
            }
            if feed.hasEnded, !current.hurried { (current.hurried, current.pace) = (true, RetryPace()) }
            let delay = current.pace.next(usesToken: connector.usesTokens && failure?.isBeforeItsToken != true, hurried: current.hurried)
            outage = current
            Log.meetings.notice("Transcription \(source.rawValue, privacy: .public) lost, next attempt in \(delay, privacy: .public) s")
            try await feed.sleep(for: delay)
        }
        output.yield(.ended)
    }

    // MARK: - Une connexion

    /// L'audio retenu d'abord, puis l'audio en direct ; les messages du serveur remontent, datés depuis le début de cette
    /// session. `Watch` dit quand s'arrêter.
    private static func stream(_ socket: ScribeSocket, opened: AudioFeed.Opened, feed: AudioFeed, ledger: Ledger,
                               output: Output) async throws -> ConnectionEnd {
        try await withThrowingTaskGroup(of: ConnectionEnd.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                for (index, start) in stride(from: 0, to: opened.replay.count, by: replayChunkBytes).enumerated() {
                    if index > 0, index.isMultiple(of: replayBlockChunks) { try await socket.waitUntilReceived() }
                    try await socket.send(opened.replay.subdata(in: start..<min(start + replayChunkBytes, opened.replay.count)))
                }
                for await pcm in opened.live { try await socket.send(pcm) }
                guard feed.hasEnded else { return .lost }
                try await socket.send(Data(), commit: true)
                while true { try await Task.sleep(for: .seconds(60)) } // `watch` dira quand c'est fini
            }
            group.addTask {
                while true {
                    let event = try await socket.receive()
                    let receivedAtMs = feed.endMs
                    switch event {
                    case .sessionStarted, .ignored, .failure: break
                    case .partial, .committed, .committedWithTimestamps, .diarized:
                        output.yield(.event(event, sessionOffsetMs: opened.startMs, receivedAtMs: receivedAtMs))
                    }
                    ledger.update { $0.apply(event, from: opened.startMs, at: ledger.now) }
                }
            }
            group.addTask { try await watch(socket, startMs: opened.startMs, feed: feed, ledger: ledger) }
            do {
                return try await group.next() ?? .lost
            } catch let error as TranscriptionError where error.endsTheMeeting {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                return .lost
            }
        }
    }

    /// Suit ce que le serveur a reçu, et voit trois choses que la connexion ne dit pas : le réseau s'est tu, tout est écrit,
    /// ou les derniers mots ne viendront pas.
    private static func watch(_ socket: ScribeSocket, startMs: Int, feed: AudioFeed, ledger: Ledger) async throws -> ConnectionEnd {
        var endedAt: ContinuousClock.Instant?
        var receivedAllAt: ContinuousClock.Instant?
        while true {
            if feed.hasEnded { endedAt = endedAt ?? .now }
            // Trois pings sans réponse ; à l'arrêt, on n'a que quelques secondes pour s'en apercevoir et recommencer, mais la
            // réponse d'avant a peut-être déjà trois secondes : on ne compte que depuis.
            socket.ping(every: endedAt == nil ? .seconds(3) : .milliseconds(500))
            let isClosing = endedAt.map { $0.duration(to: .now) > .seconds(3) } ?? false
            if socket.isSilent(for: isClosing ? .seconds(3) : .seconds(9)) {
                Log.meetings.notice("Transcription silent, reopening")
                return .lost
            }
            let received = socket.received
            ledger.update { $0.received(untilMs: startMs + received.ms, isFinal: received.hasCommit, at: ledger.seconds(at: received.aliveAt)) }
            if feed.hasEnded {
                let (position, endMs) = (ledger.position, feed.endMs)
                if position.isSettled(endMs: endMs) { return .complete }
                if position.hasReceived(endMs: endMs) { receivedAllAt = receivedAllAt ?? .now }
                if let receivedAllAt, receivedAllAt.duration(to: .now) > lastWordsLimit { return .unanswered }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Les derniers mots arrivent en une seconde ou deux, et quatre secondes sans rien après eux disent que c'est fini :
    /// au-delà, une phrase validée n'a jamais eu ses mots datés.
    private static let lastWordsLimit: Duration = .seconds(15)
}

/// Où en est un flux, d'une connexion à l'autre. Annonce chaque avancée.
private final class Ledger: Sendable {
    private let state: OSAllocatedUnfairLock<SettledPosition>
    private let output: AsyncThrowingStream<TranscriberOutput, Error>.Continuation
    private let start = ContinuousClock.now

    init(_ output: AsyncThrowingStream<TranscriberOutput, Error>.Continuation, source: TranscriptSource) {
        self.output = output
        state = OSAllocatedUnfairLock(initialState: SettledPosition(written: .inMeeting(source)))
    }

    var position: SettledPosition { state.withLock { $0 } }
    var now: Double { seconds(at: .now) }
    func seconds(at instant: ContinuousClock.Instant) -> Double { start.duration(to: instant) / .seconds(1) }

    func update(_ change: @Sendable (inout SettledPosition) -> Void) {
        state.withLock { position in
            let before = position.ms
            change(&position)
            if position.ms > before { output.yield(.settled(untilMs: position.ms)) }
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
        var lastSoundAt = ContinuousClock.now
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var endMs: Int { state.withLock(\.buffer.endMs) }
    var hasEnded: Bool { state.withLock(\.ended) }

    func receive(_ pcm: Data) {
        state.withLock { state in
            state.buffer.append(pcm)
            state.lastSoundAt = .now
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

    /// Attend que l'audio arrive, ou qu'il soit fini : rend la main aussitôt si la capture en donne.
    func waitForSound() async throws {
        while state.withLock({ !$0.ended && $0.lastSoundAt.duration(to: .now) > .seconds(2) }) {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Attend entre deux essais ; l'audio qui finit entre-temps (arrêt, pause) n'a plus que quelques secondes devant lui.
    func sleep(for seconds: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        let wasEnded = hasEnded
        while ContinuousClock.now < deadline, hasEnded == wasEnded { try await Task.sleep(for: .milliseconds(100)) }
    }
}
