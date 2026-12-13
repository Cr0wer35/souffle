import Foundation
import Observation
import SouffleCore
import os

/// Enregistre une réunion : le micro (« Moi ») et le son du Mac (les autres), chacun transcrit par sa propre
/// session, assemblés en une transcription datée et écrite au fil de l'eau : un plantage ne perd que les dernières
/// secondes. `RecorderMachine` décide ; cette classe exécute ses actions.
///
/// Le temps de la réunion est celui de l'horloge, pauses comprises (ms depuis le début) ; l'indicateur montre le
/// temps enregistré. Aucun audio n'est gardé, aucun texte n'est écrit dans les journaux.
@MainActor
@Observable
final class MeetingRecorder {
    enum Status: Equatable {
        case idle
        case recording
        /// Une transcription se reconnecte ; l'enregistrement continue.
        case reconnecting
        case paused
        /// Plus rien n'est capté ; les derniers mots arrivent et la réunion s'écrit.
        case saving
        /// Fin d'un enregistrement, montrée quelques secondes (jamais `.deleted`, qui ne montre rien).
        case finished(RecordingEnd)
    }

    private(set) var status: Status = .idle
    /// Temps enregistré, pauses exclues.
    private(set) var recordedSeconds: Double = 0
    /// Réunion en cours de création sur disque : rien n'est capté avant que ce soit fait.
    private var starting: ActiveMeeting?
    /// Réunions qui se ferment : leur écriture finale n'est pas encore faite.
    private var closingIDs: Set<UUID> = []
    /// Fins à montrer après celle en cours (`announce`).
    private var queuedEnds: [RecordingEnd] = []

    private static let appendInterval = 5
    private static let finishedVisibleFor: Duration = .seconds(3)
    /// Au-delà, l'arrêt n'attend plus les derniers mots des transcriptions.
    private static let closeBudget: Duration = .seconds(10)
    /// Après une capture relancée, ce qu'on laisse à l'ancienne session pour rendre ses derniers mots.
    private static let previousSessionBudget: Duration = .seconds(6)

    private let makeStore: () throws -> any MeetingStore
    private let makeTranscriber: () -> any MeetingTranscriber
    private let requestNotes: (UUID) -> Void
    private let closed: () -> Void
    private var machine = RecorderMachine()
    private var active: ActiveMeeting?
    private var ticker: Task<Void, Never>?

    /// `makeStore` n'est appelé qu'au premier enregistrement : rien n'est créé sur disque avant. `requestNotes` :
    /// une réunion arrêtée normalement est écrite entière ; ses notes peuvent commencer.
    /// `closed` : une réunion vient d'être fermée, quelle qu'en soit l'issue (les réunions gardées ont changé).
    init(makeStore: @escaping () throws -> any MeetingStore, makeTranscriber: @escaping () -> any MeetingTranscriber,
         requestNotes: @escaping (UUID) -> Void, closed: @escaping () -> Void) {
        self.makeStore = makeStore
        self.makeTranscriber = makeTranscriber
        self.requestNotes = requestNotes
        self.closed = closed
    }

    var isRecording: Bool { machine.isRecording }

    /// Réunions enregistrées ou en train de se fermer : ni supprimées, ni effacées par « Supprimer toutes les
    /// réunions » avant leur écriture finale.
    var meetingsInProgress: Set<UUID> {
        closingIDs.union([active?.id, starting?.id].compactMap { $0 })
    }

    /// La réunion est d'abord créée sur disque ; les captures, et donc l'envoi du son à ElevenLabs, ne démarrent
    /// qu'ensuite (`RecordingStart`). Une création ratée ne capte rien et le dit.
    func start(platform: CallPlatform?) {
        guard !machine.isRecording, starting == nil else { return }
        let store: any MeetingStore
        do {
            store = try makeStore()
        } catch {
            Log.meetings.error("Meeting store unavailable: \(error.localizedDescription, privacy: .public)")
            announce(.notSaved)
            return
        }
        let now = Self.now
        let meeting = ActiveMeeting(store: store, platform: platform, startUptime: now)
        starting = meeting
        Task {
            do {
                try await RecordingStart.begin(meeting.record(status: .recording), in: store) {
                    active = meeting
                    recordedSeconds = 0
                    perform(machine.handle(.start(platform: platform, at: now)))
                }
            } catch {
                Log.meetings.error("Meeting creation failed, nothing captured: \(error.localizedDescription, privacy: .public)")
                announce(.notSaved)
            }
            starting = nil
        }
    }

    func stop() { perform(machine.handle(.stop(at: Self.now))) }
    func pause() { perform(machine.handle(.pause(at: Self.now))) }
    func resume() { perform(machine.handle(.resume(at: Self.now))) }
    /// L'appel enregistré est fini (`CallWatcher`) : arrêt normal, notes comprises.
    func callEnded() { perform(machine.handle(.callEnded(at: Self.now))) }

    // MARK: - Actions de la machine

    private func perform(_ actions: [RecorderAction]) {
        guard let meeting = active else { return }
        for action in actions {
            switch action {
            case .startCapture(let platform):
                Log.meetings.notice("Recording started, platform \(platform?.rawValue ?? "none", privacy: .public)")
                openSpan(for: meeting, atMs: 0)
                startTicker()
            case .pauseCapture:
                Log.meetings.notice("Recording paused")
                meeting.closeSpan()
            case .resumeCapture:
                Log.meetings.notice("Recording resumed")
                openSpan(for: meeting, atMs: meeting.milliseconds(at: Self.now))
            case .markPause(let from, let to):
                meeting.assembler.markPause(fromMs: meeting.milliseconds(at: from), toMs: meeting.milliseconds(at: to))
                meeting.collectGaps()
            case .stopCapture:
                meeting.closeSpan()
            case .showIndicator(let indicator):
                status = switch indicator {
                case .recording: .recording
                case .reconnecting: .reconnecting
                case .paused: .paused
                }
            case .hideIndicator:
                break // la fin s'affiche avec `closeMeeting`, qui connaît l'issue
            case .closeMeeting(let meetingStatus):
                close(meeting, as: meetingStatus)
            case .requestNotes:
                meeting.wantsNotes = true // demandées après l'écriture finale, dans `close`
            }
        }
        // Après la fin, le temps reste celui de l'enregistrement, affiché avec « Réunion enregistrée ».
        if machine.isRecording { recordedSeconds = machine.recordedSeconds(at: Self.now) }
    }

    /// La machine est déjà au repos : la réunion se termine à part, le temps que les transcriptions rendent leurs
    /// derniers mots, puis elle est écrite entière avec son statut final. La fin ne s'annonce qu'après cette écriture.
    private func close(_ meeting: ActiveMeeting, as meetingStatus: MeetingStatus) {
        active = nil
        closingIDs.insert(meeting.id)
        ticker?.cancel()
        ticker = nil
        status = .saving
        Task { [weak self] in
            await meeting.waitForTranscriptions(budget: Self.closeBudget)
            let write = await meeting.finish(meeting.record(status: meetingStatus, endedAt: Date()))
            let close = RecordingClose(status: meetingStatus, failureReason: meeting.failureReason,
                                       wantsNotes: meeting.wantsNotes, write: write)
            Log.meetings.notice("Recording closed as \(meetingStatus.rawValue, privacy: .public), \(meeting.assembler.segments.count, privacy: .public) segments, \(meeting.assembler.gaps.count, privacy: .public) gaps, final write \(String(describing: write), privacy: .public)")
            guard let self else { return }
            closingIDs.remove(meeting.id)
            closed()
            if close.requestsNotes { requestNotes(meeting.id) }
            end(close.end)
        }
    }

    /// Un nouvel enregistrement a pu commencer pendant la fermeture : sa languette reste.
    private func end(_ end: RecordingEnd) {
        guard status == .saving else { return }
        show(end)
    }

    /// Une fin qui n'est pas celle de la réunion qui se ferme (une création ratée) attend que celle-ci soit montrée :
    /// jamais l'une par-dessus l'autre.
    private func announce(_ end: RecordingEnd) {
        switch status {
        case .saving, .finished: queuedEnds.append(end)
        case .idle, .recording, .reconnecting, .paused: show(end)
        }
    }

    /// Une réunion supprimée ne montre rien ; les autres fins restent quelques secondes, puis la suivante en attente.
    private func show(_ end: RecordingEnd) {
        guard end != .deleted else {
            showNextOrIdle()
            return
        }
        status = .finished(end)
        Task {
            try? await Task.sleep(for: Self.finishedVisibleFor)
            if status == .finished(end) { showNextOrIdle() }
        }
    }

    private func showNextOrIdle() {
        if queuedEnds.isEmpty {
            status = .idle
        } else {
            show(queuedEnds.removeFirst())
        }
    }

    // MARK: - Captures et transcriptions

    /// Une plage d'enregistrement, du début ou d'une reprise jusqu'à la pause ou l'arrêt : deux captures, une session
    /// de transcription par source. Chaque source est placée sur l'horloge par son `AudioTimeline` : au début de son
    /// premier morceau (le son du Mac démarre jusqu'à 2 s après le micro), puis, après un trou (capture relancée),
    /// sur une nouvelle session ancrée à la reprise.
    private func openSpan(for meeting: ActiveMeeting, atMs startMs: Int) {
        let transcriber = makeTranscriber()
        let span = CaptureSpan()
        meeting.span = span
        let startUptime = meeting.startUptime
        var onChunk: [TranscriptSource: @Sendable (AudioCapture.Chunk) -> Void] = [:]
        // Un seul passage par le thread principal par capture : le premier son du Mac qui n'est pas que des zéros.
        let systemSoundSeen = OSAllocatedUnfairLock(initialState: false)
        for source in TranscriptSource.allCases {
            let session = SourceSession(anchorMs: nil)
            let route = SourceRoute(session: session)
            span.routes[source] = route
            span.read(transcriber.outputs(audio: session.audio, source: source), source: source) { [weak self] outputs in
                await self?.read(outputs, of: session, from: source, for: meeting, fallbackAnchorMs: startMs)
            }
            onChunk[source] = { chunk in
                if source == .system, !systemSoundSeen.withLock({ $0 }), !chunk.isExactlySilent,
                   systemSoundSeen.withLock({ seen in defer { seen = true }; return !seen }) {
                    Task { @MainActor in Self.note(.soundCaptured) }
                }
                let arrivedAtMs = Int(((ProcessInfo.processInfo.systemUptime - startUptime) * 1000).rounded())
                guard let restart = route.deliver(chunk.pcm, arrivedAtMs: arrivedAtMs) else { return }
                Task { @MainActor [weak self] in
                    self?.reopen(source, after: restart, of: meeting, in: span, with: transcriber)
                }
            }
        }
        // Un échec au démarrage est traité après les actions en cours de la machine, jamais au milieu.
        do {
            try span.microphone.start(onChunk: onChunk[.microphone]!, onFailure: { [weak self] in
                Task { @MainActor in self?.lose(.microphone, of: meeting, reason: "Micro perdu") }
            })
        } catch {
            let reason = error.localizedDescription
            Task { @MainActor [weak self] in self?.lose(.microphone, of: meeting, reason: reason) }
            return
        }
        do {
            try span.system.start(onChunk: onChunk[.system]!, onFailure: { [weak self] failure in
                Task { @MainActor in self?.systemAudioFailed(failure, of: meeting) }
            })
        } catch {
            Task { @MainActor [weak self] in self?.lose(.system, of: meeting, reason: "Son du Mac indisponible sur ce macOS") }
        }
    }

    private func systemAudioFailed(_ failure: SystemAudioFailure, of meeting: ActiveMeeting) {
        switch failure {
        case .silentWhileAudioPlays:
            // Permission probablement refusée (T2) : la réunion continue avec le micro ; les Réglages le disent.
            Log.meetings.error("System audio silent while audio plays")
            Self.note(.silentWhileAudioPlays)
        case .unavailableOnThisMacOS, .tapCreationFailed, .deviceLost:
            lose(.system, of: meeting, reason: "Son du Mac perdu")
        }
    }

    /// Ce que la capture a montré de la permission « son du Mac », gardé pour la carte des Réglages.
    private static func note(_ evidence: SystemAudioAccess.Evidence) {
        Preferences.systemAudioAccess = Preferences.systemAudioAccess.after(evidence)
    }

    private func read(_ outputs: AsyncThrowingStream<TranscriberOutput, Error>, of session: SourceSession,
                      from source: TranscriptSource, for meeting: ActiveMeeting, fallbackAnchorMs: Int) async {
        do {
            for try await output in outputs {
                // Une sortie suit toujours un premier morceau ; le début de la plage n'est qu'un repli.
                receive(output.shifted(by: session.anchor ?? fallbackAnchorMs), from: source, for: meeting)
            }
        } catch {
            lose(source, of: meeting, reason: error.localizedDescription)
        }
    }

    /// Capture relancée : rien n'a été capté pendant le trou, la source repart sur une nouvelle session. Ses sorties
    /// attendent la fin de la précédente (ses derniers mots, datés avant le trou, ne passent pas pour des doublons) ;
    /// le trou est alors inscrit comme une connexion perdue, sans passer par l'indicateur.
    private func reopen(_ source: TranscriptSource, after restart: SourceRoute.Restart, of meeting: ActiveMeeting,
                        in span: CaptureSpan, with transcriber: any MeetingTranscriber) {
        Log.meetings.notice("Capture \(source.rawValue, privacy: .public) restarted after \(restart.toMs - restart.fromMs, privacy: .public) ms without audio")
        span.read(transcriber.outputs(audio: restart.session.audio, source: source), source: source,
                  afterPreviousWithin: Self.previousSessionBudget) { [weak self] outputs in
            guard let self else { return }
            meeting.assembler.apply(.connectionLost(atMs: restart.fromMs), from: source)
            meeting.assembler.apply(.sessionRestarted(offsetMs: restart.toMs), from: source)
            meeting.collectGaps()
            // L'ancienne session se reconnectait peut-être : elle est fermée et ne dira jamais qu'elle est revenue.
            if meeting === self.active { self.perform(self.machine.handle(.connectionRestored(source))) }
            await self.read(outputs, of: restart.session, from: source, for: meeting, fallbackAnchorMs: restart.toMs)
        }
    }

    private func receive(_ output: TranscriberOutput, from source: TranscriptSource, for meeting: ActiveMeeting) {
        meeting.pendingSegments += meeting.assembler.apply(output, from: source)
        meeting.collectGaps()
        guard meeting === active else { return } // derniers mots d'une réunion déjà close
        switch output {
        case .connectionLost: perform(machine.handle(.connectionLost(source)))
        case .sessionRestarted: perform(machine.handle(.connectionRestored(source)))
        case .event: break
        }
    }

    private func lose(_ source: TranscriptSource, of meeting: ActiveMeeting, reason: String) {
        guard meeting === active else { return }
        Log.meetings.error("Source \(source.rawValue, privacy: .public) lost")
        meeting.failureReason = meeting.failureReason ?? reason
        perform(machine.handle(.sourceFailed(source)))
    }

    // MARK: - Horloge

    /// Chaque seconde : durée maximale et temps affiché ; toutes les 5 s, les nouveaux segments vont sur disque.
    private func startTicker() {
        ticker = Task { [weak self] in
            var count = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, let meeting = self.active else { return }
                count += 1
                self.perform(self.machine.handle(.tick(at: Self.now)))
                if count % Self.appendInterval == 0 { meeting.appendPending() }
            }
        }
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }
}

/// Une réunion en cours d'enregistrement : sa transcription, ce qui reste à écrire, et la file des écritures.
@MainActor
private final class ActiveMeeting {
    let id = UUID()
    let startedAt = Date()
    let startUptime: Double
    let platform: CallPlatform?
    var assembler = TranscriptAssembler()
    var pendingSegments: [TranscriptSegment] = []
    var pendingGaps: [TranscriptGap] = []
    var span: CaptureSpan?
    var failureReason: String?
    /// La machine a demandé les notes (arrêt normal) : elles partent une fois la réunion écrite.
    var wantsNotes = false
    private var gapsCollected = 0
    private var closingSpans: [CaptureSpan] = []
    private let store: any MeetingStore
    /// Ajouts dans l'ordre ; la version finale les attend (`finish`). La création précède tout (`RecordingStart`).
    private var lastWrite: Task<Void, Never>?

    init(store: any MeetingStore, platform: CallPlatform?, startUptime: Double) {
        self.store = store
        self.platform = platform
        self.startUptime = startUptime
    }

    func milliseconds(at uptime: Double) -> Int {
        Int(((uptime - startUptime) * 1000).rounded())
    }

    func record(status: MeetingStatus, endedAt: Date? = nil) -> MeetingRecord {
        MeetingRecord(id: id, startedAt: startedAt, endedAt: endedAt, platform: platform,
                      title: MeetingRecord.defaultTitle(platform: platform), status: status,
                      segments: assembler.segments, gaps: assembler.gaps)
    }

    func collectGaps() {
        pendingGaps += assembler.gaps.dropFirst(gapsCollected)
        gapsCollected = assembler.gaps.count
    }

    func appendPending() {
        guard !pendingSegments.isEmpty || !pendingGaps.isEmpty else { return }
        let (segments, gaps) = (pendingSegments, pendingGaps)
        pendingSegments = []
        pendingGaps = []
        write { [id] store in try await store.append(segments, gaps: gaps, to: id) }
    }

    func write(_ operation: @escaping @Sendable (any MeetingStore) async throws -> Void) {
        let previous = lastWrite
        lastWrite = Task { [store] in
            await previous?.value
            do {
                try await operation(store)
            } catch {
                Log.meetings.error("Meeting write failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// L'écriture finale, après toutes les autres. Jamais une recréation : supprimée entre-temps, la réunion le reste.
    func finish(_ record: MeetingRecord) async -> FinalWrite {
        await lastWrite?.value
        do {
            try await store.finishRecording(record)
            return .written
        } catch MeetingStoreError.notFound {
            return .meetingGone
        } catch {
            Log.meetings.error("Final meeting write failed: \(error.localizedDescription, privacy: .public)")
            // Sans attendre le prochain lancement : comptée, purgeable et supprimable comme les autres.
            do {
                try await store.markInterrupted(record.id)
            } catch {
                Log.meetings.error("Marking the meeting interrupted failed: \(error.localizedDescription, privacy: .public)")
            }
            return .failed
        }
    }

    /// Coupe les captures ; les transcriptions finissent seules après leurs derniers mots.
    func closeSpan() {
        guard let span else { return }
        span.close()
        closingSpans.append(span)
        self.span = nil
    }

    func waitForTranscriptions(budget: Duration) async {
        await waitForAll(closingSpans.flatMap(\.readers), budget: budget)
    }
}

/// Attend des tâches, pas au-delà de `budget` ; celles qui tournent encore sont annulées.
private func waitForAll(_ tasks: [Task<Void, Never>], budget: Duration) async {
    await withTaskGroup(of: Void.self) { group in
        group.addTask { for task in tasks { await task.value } }
        group.addTask { try? await Task.sleep(for: budget) }
        await group.next()
        group.cancelAll()
    }
    tasks.forEach { $0.cancel() }
}

/// Les deux captures d'une plage d'enregistrement, où va l'audio de chaque source, et les tâches qui lisent leurs
/// transcriptions : une par session, chacune après la précédente de sa source.
@MainActor
private final class CaptureSpan {
    let microphone = AudioCapture()
    let system = SystemAudioCapture()
    var routes: [TranscriptSource: SourceRoute] = [:]
    private(set) var readers: [Task<Void, Never>] = []
    private var lastReader: [TranscriptSource: Task<Void, Never>] = [:]

    /// Lit les sorties d'une session de `source`, après la fin de la précédente (ou au plus tard après `budget`).
    func read(_ outputs: AsyncThrowingStream<TranscriberOutput, Error>, source: TranscriptSource,
              afterPreviousWithin budget: Duration = .zero,
              _ body: @escaping @MainActor (AsyncThrowingStream<TranscriberOutput, Error>) async -> Void) {
        let previous = lastReader[source]
        let reader = Task { @MainActor in
            if let previous { await waitForAll([previous], budget: budget) }
            await body(outputs)
        }
        lastReader[source] = reader
        readers.append(reader)
    }

    func close() {
        microphone.stop()
        system.stop()
        routes.values.forEach { $0.close() }
    }
}

/// Une session de transcription d'une source : son audio et sa place dans la réunion, connue à son premier morceau.
private final class SourceSession: Sendable {
    let audio: AsyncStream<Data>
    let feed: AsyncStream<Data>.Continuation
    private let anchorMs: OSAllocatedUnfairLock<Int?>

    init(anchorMs: Int?) {
        (audio, feed) = AsyncStream<Data>.makeStream()
        self.anchorMs = OSAllocatedUnfairLock(initialState: anchorMs)
    }

    var anchor: Int? {
        get { anchorMs.withLock { $0 } }
        set { anchorMs.withLock { $0 = newValue } }
    }
}

/// Où va l'audio d'une source : la session en cours, remplacée après un trou. Appelée sur le thread audio.
private final class SourceRoute: Sendable {
    struct Restart: Sendable {
        let fromMs: Int
        let toMs: Int
        let session: SourceSession
    }

    private struct State {
        var timeline = AudioTimeline()
        var session: SourceSession
        var closed = false
    }

    private let state: OSAllocatedUnfairLock<State>

    init(session: SourceSession) {
        state = OSAllocatedUnfairLock(initialState: State(session: session))
    }

    /// Envoie le morceau à sa session ; après un trou, ferme l'ancienne et renvoie la nouvelle, à lire.
    func deliver(_ pcm: Data, arrivedAtMs: Int) -> Restart? {
        let routed: (target: SourceSession, closing: SourceSession?, restart: Restart?)? = state.withLock { state in
            guard !state.closed else { return nil }
            switch state.timeline.place(bytes: pcm.count, arrivedAtMs: arrivedAtMs) {
            case .start(let anchorMs):
                state.session.anchor = anchorMs
                return (state.session, nil, nil)
            case .same:
                return (state.session, nil, nil)
            case .afterHole(let fromMs, let toMs):
                let previous = state.session
                state.session = SourceSession(anchorMs: toMs)
                return (state.session, previous, Restart(fromMs: fromMs, toMs: toMs, session: state.session))
            }
        }
        guard let routed else { return nil }
        routed.closing?.feed.finish()
        routed.target.feed.yield(pcm)
        return routed.restart
    }

    /// Plus rien n'est envoyé ; la session en cours finit avec ses derniers mots.
    func close() {
        let session = state.withLock { state in
            state.closed = true
            return state.session
        }
        session.feed.finish()
    }
}
