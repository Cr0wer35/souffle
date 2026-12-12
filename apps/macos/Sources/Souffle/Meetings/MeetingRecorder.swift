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
        /// Fin d'un enregistrement, montrée quelques secondes.
        case finished(Outcome)
    }

    enum Outcome: Equatable {
        case saved
        /// Arrêté sur un échec ; la réunion est gardée comme interrompue avec ce qui a été transcrit.
        case stopped(reason: String)
    }

    private(set) var status: Status = .idle
    /// Temps enregistré, pauses exclues.
    private(set) var recordedSeconds: Double = 0

    private static let appendInterval = 5
    private static let finishedVisibleFor: Duration = .seconds(3)
    /// Au-delà, l'arrêt n'attend plus les derniers mots des transcriptions.
    private static let closeBudget: Duration = .seconds(10)

    private let makeStore: () throws -> any MeetingStore
    private let makeTranscriber: () -> any MeetingTranscriber
    private var machine = RecorderMachine()
    private var active: ActiveMeeting?
    private var ticker: Task<Void, Never>?

    /// `makeStore` n'est appelé qu'au premier enregistrement : rien n'est créé sur disque avant.
    init(makeStore: @escaping () throws -> any MeetingStore, makeTranscriber: @escaping () -> any MeetingTranscriber) {
        self.makeStore = makeStore
        self.makeTranscriber = makeTranscriber
    }

    var isRecording: Bool { machine.isRecording }

    func start(platform: CallPlatform?) {
        guard !machine.isRecording else { return }
        let store: any MeetingStore
        do {
            store = try makeStore()
        } catch {
            Log.meetings.error("Meeting store unavailable: \(error.localizedDescription, privacy: .public)")
            show(.stopped(reason: "Réunions illisibles"))
            return
        }
        let now = Self.now
        active = ActiveMeeting(store: store, platform: platform, startUptime: now)
        recordedSeconds = 0
        perform(machine.handle(.start(platform: platform, at: now)))
    }

    func stop() { perform(machine.handle(.stop(at: Self.now))) }
    func pause() { perform(machine.handle(.pause(at: Self.now))) }
    func resume() { perform(machine.handle(.resume(at: Self.now))) }

    // MARK: - Actions de la machine

    private func perform(_ actions: [RecorderAction]) {
        guard let meeting = active else { return }
        for action in actions {
            switch action {
            case .startCapture(let platform):
                Log.meetings.notice("Recording started, platform \(platform?.rawValue ?? "none", privacy: .public)")
                let record = meeting.record(status: .recording)
                meeting.write { store in try await store.save(record) }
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
                break // Phase 6 : les notes sont un travail à part
            }
        }
        // Après la fin, le temps reste celui de l'enregistrement, affiché avec « Réunion enregistrée ».
        if machine.isRecording { recordedSeconds = machine.recordedSeconds(at: Self.now) }
    }

    /// La machine est déjà au repos : la réunion se termine à part, le temps que les transcriptions rendent leurs
    /// derniers mots, puis elle est écrite entière avec son statut final.
    private func close(_ meeting: ActiveMeeting, as meetingStatus: MeetingStatus) {
        active = nil
        ticker?.cancel()
        ticker = nil
        let outcome: Outcome = meetingStatus == .interrupted
            ? .stopped(reason: meeting.failureReason ?? "Source perdue")
            : .saved
        // Plus rien n'est capté : la fin s'affiche tout de suite ; l'écriture finale suit en arrière-plan.
        show(outcome)
        Task {
            await meeting.waitForTranscriptions(budget: Self.closeBudget)
            let record = meeting.record(status: meetingStatus, endedAt: Date())
            meeting.write { store in try await store.save(record) }
            await meeting.writesDone()
            Log.meetings.notice("Recording closed as \(meetingStatus.rawValue, privacy: .public), \(meeting.assembler.segments.count, privacy: .public) segments, \(meeting.assembler.gaps.count, privacy: .public) gaps")
        }
    }

    private func show(_ outcome: Outcome) {
        status = .finished(outcome)
        Task {
            try? await Task.sleep(for: Self.finishedVisibleFor)
            if status == .finished(outcome) { status = .idle }
        }
    }

    // MARK: - Captures et transcriptions

    /// Une plage d'enregistrement, du début ou d'une reprise jusqu'à la pause ou l'arrêt : deux captures, deux
    /// sessions de transcription. Les positions d'une source comptent depuis son premier morceau d'audio : elles
    /// sont replacées à l'instant où ce morceau est arrivé (le son du Mac démarre jusqu'à 2 s après le micro).
    private func openSpan(for meeting: ActiveMeeting, atMs startMs: Int) {
        let transcriber = makeTranscriber()
        let span = CaptureSpan()
        meeting.span = span
        let startUptime = meeting.startUptime
        var onChunk: [TranscriptSource: @Sendable (AudioCapture.Chunk) -> Void] = [:]
        for source in TranscriptSource.allCases {
            let (audio, feed) = AsyncStream<Data>.makeStream()
            span.feeds[source] = feed
            let firstChunkMs = OSAllocatedUnfairLock<Int?>(initialState: nil)
            onChunk[source] = { chunk in
                firstChunkMs.withLock { first in
                    if first == nil { first = Int(((ProcessInfo.processInfo.systemUptime - startUptime) * 1000).rounded()) }
                }
                feed.yield(chunk.pcm)
            }
            span.readers.append(Task { [weak self] in
                do {
                    for try await output in transcriber.outputs(audio: audio, source: source) {
                        // Une sortie suit toujours un premier morceau ; `startMs` n'est qu'un repli.
                        let anchor = firstChunkMs.withLock { $0 } ?? startMs
                        self?.receive(output.shifted(by: anchor), from: source, for: meeting)
                    }
                } catch {
                    self?.lose(source, of: meeting, reason: error.localizedDescription)
                }
            })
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
            // Permission probablement refusée (T2) : la réunion continue avec le micro ; les Réglages le diront (Phase 8).
            Log.meetings.error("System audio silent while audio plays")
        case .unavailableOnThisMacOS, .tapCreationFailed, .deviceLost:
            lose(.system, of: meeting, reason: "Son du Mac perdu")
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
    private var gapsCollected = 0
    private var closingSpans: [CaptureSpan] = []
    private let store: any MeetingStore
    /// Écritures dans l'ordre : création, ajouts, version finale.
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
                      title: platform.map { "Appel \($0.displayName)" } ?? "Réunion", status: status,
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

    func writesDone() async {
        await lastWrite?.value
    }

    /// Coupe les captures ; les transcriptions finissent seules après leurs derniers mots.
    func closeSpan() {
        guard let span else { return }
        span.close()
        closingSpans.append(span)
        self.span = nil
    }

    func waitForTranscriptions(budget: Duration) async {
        let readers = closingSpans.flatMap(\.readers)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for reader in readers { await reader.value } }
            group.addTask { try? await Task.sleep(for: budget) }
            await group.next()
            group.cancelAll()
        }
        readers.forEach { $0.cancel() }
    }
}

/// Les deux captures d'une plage d'enregistrement et les tâches qui lisent leurs transcriptions.
@MainActor
private final class CaptureSpan {
    let microphone = AudioCapture()
    let system = SystemAudioCapture()
    var feeds: [TranscriptSource: AsyncStream<Data>.Continuation] = [:]
    var readers: [Task<Void, Never>] = []

    func close() {
        microphone.stop()
        system.stop()
        feeds.values.forEach { $0.finish() }
    }
}
