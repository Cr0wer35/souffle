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
    /// « Votre réunion est terminée ? », après un long silence ; nil : rien à demander.
    private(set) var endQuestion: EndQuestion?
    struct EndQuestion: Equatable {
        /// Sans réponse, la réunion s'arrête.
        let stopsAlone: Bool
    }
    /// Un appel reconnu dure encore : sa fin est connue, le silence ne l'arrête pas.
    @ObservationIgnored var isInCall: () -> Bool = { false }
    @ObservationIgnored var silenceTiming = MeetingSilence.Timing()
    @ObservationIgnored private var silence = MeetingSilence(at: 0)
    @ObservationIgnored private var notesSeen = ""
    /// Réunion en cours de création sur disque : rien n'est capté avant que ce soit fait.
    private var starting: MeetingTask?
    /// Réunions qui se ferment : leur écriture finale n'est pas encore faite.
    private var closing: [UUID: MeetingTask] = [:]
    /// Fins à montrer après celle en cours (`announce`).
    private var queuedEnds: [RecordingEnd] = []

    private static let appendInterval = 5
    private static let finishedVisibleFor: Duration = .seconds(3)
    /// Au-delà, l'arrêt n'attend plus les derniers mots des transcriptions.
    private static let closeBudget: Duration = .seconds(10)
    /// La même attente quand Souffle quitte, dans les 3 s que l'app s'accorde (`applicationShouldTerminate`).
    private static let quitBudget: Duration = .seconds(2)
    /// Après une capture relancée, ce qu'on laisse à l'ancienne session pour rendre ses derniers mots.
    private static let previousSessionBudget: Duration = .seconds(12)

    private let makeStore: () throws -> any MeetingStore
    private let makeTranscriber: () -> any MeetingTranscriber
    private let keepNotes: (String, UUID) -> Void
    private let requestNotes: (UUID) -> Void
    private let closed: () -> Void
    private var machine = RecorderMachine()
    private var active: ActiveMeeting?
    private var ticker: Task<Void, Never>?
    /// Souffle quitte : les notes, qui prennent plus de temps, se demandent ensuite depuis la réunion.
    private var quitting = false
    /// Lu sur le thread audio : pendant une dictée, le micro de la réunion ne donne que du silence.
    private let dictating = OSAllocatedUnfairLock(initialState: false)

    /// `makeStore` n'est appelé qu'au premier enregistrement : rien n'est créé sur disque avant. `keepNotes` : les notes
    /// de l'utilisateur que le disque a refusées jusqu'au bout, à garder et à réécrire ailleurs. `requestNotes` :
    /// une réunion arrêtée normalement est écrite entière ; ses notes peuvent commencer.
    /// `closed` : une réunion vient d'être fermée, quelle qu'en soit l'issue (les réunions gardées ont changé).
    init(makeStore: @escaping () throws -> any MeetingStore, makeTranscriber: @escaping () -> any MeetingTranscriber,
         keepNotes: @escaping (String, UUID) -> Void, requestNotes: @escaping (UUID) -> Void, closed: @escaping () -> Void) {
        self.makeStore = makeStore
        self.makeTranscriber = makeTranscriber
        self.keepNotes = keepNotes
        self.requestNotes = requestNotes
        self.closed = closed
    }

    var isRecording: Bool { machine.isRecording }
    /// La réunion captée ou en pause.
    var capturedID: UUID? { active?.id }
    /// La même, pour la petite fenêtre : ses notes et ce qui s'y dit.
    var call: LiveCall? { active?.call }

    /// Réunions enregistrées ou en train de se fermer : ni supprimées, ni effacées par « Supprimer toutes les
    /// réunions » avant leur écriture finale.
    var meetingsInProgress: Set<UUID> {
        Set(closing.keys).union([active?.id, starting?.meeting.id].compactMap { $0 })
    }

    /// La réunion est d'abord créée sur disque ; les captures, et donc l'envoi du son à ElevenLabs, ne démarrent
    /// qu'ensuite (`RecordingStart`). Une création ratée ne capte rien et le dit.
    func start(platform: CallPlatform?) {
        guard !machine.isRecording, starting == nil, !quitting else { return }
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
        let task = Task {
            do {
                try await RecordingStart.begin(meeting.record(status: .recording), in: store, isStillWanted: { !quitting }) {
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
        starting = MeetingTask(meeting: meeting, task: task)
    }

    func setDictating(_ value: Bool) { dictating.withLock { $0 = value } }

    func stop() { perform(machine.handle(.stop(at: Self.now))) }
    func pause() { perform(machine.handle(.pause(at: Self.now))) }
    /// « Continuer », à la question de la fin.
    func keepRecording() {
        silence.keepRecording(at: Self.now)
        endQuestion = nil
    }
    func resume() { perform(machine.handle(.resume(at: Self.now))) }
    /// L'appel enregistré est fini (`CallWatcher`) : arrêt normal, notes comprises.
    func callEnded() { perform(machine.handle(.callEnded(at: Self.now))) }

    /// Souffle quitte : l'enregistrement s'arrête, et chaque réunion qui se ferme est écrite entière avant le retour,
    /// avec les mots arrivés à temps.
    func closeForQuit() async {
        quitting = true
        await starting?.task.value
        stop()
        let meetings = Array(closing.values)
        let cut = Task {
            try await Task.sleep(for: Self.quitBudget)
            meetings.forEach { $0.meeting.cutTranscriptions() }
        }
        for closing in meetings { await closing.task.value }
        cut.cancel()
    }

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
                meeting.closeSpan(atMs: meeting.milliseconds(at: Self.now))
                meeting.call.silence()
            case .resumeCapture:
                Log.meetings.notice("Recording resumed")
                openSpan(for: meeting, atMs: meeting.milliseconds(at: Self.now))
            case .markPause(let from, let to):
                meeting.assembler.markPause(fromMs: meeting.milliseconds(at: from), toMs: meeting.milliseconds(at: to))
                meeting.collectGaps()
            case .stopCapture:
                meeting.closeSpan(atMs: meeting.milliseconds(at: Self.now))
            case .showIndicator(let indicator):
                listenAgain()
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
        endQuestion = nil
        ticker?.cancel()
        ticker = nil
        status = .saving
        meeting.saveNotes()
        let endMs = meeting.milliseconds(at: Self.now)
        let awake = StayAwake("Saving a meeting")
        let task = Task { [weak self] in
            defer { awake.end() }
            await meeting.waitForTranscriptions(budget: Self.closeBudget)
            meeting.assembler.markEnd(atMs: endMs)
            let write = await meeting.finish(meeting.record(status: meetingStatus, endedAt: Date()))
            let close = RecordingClose(status: meetingStatus, failureReason: meeting.failureReason,
                                       wantsNotes: meeting.wantsNotes, write: write)
            Log.meetings.notice("Recording closed as \(meetingStatus.rawValue, privacy: .public), \(meeting.assembler.segments.count, privacy: .public) segments, \(meeting.assembler.gaps.count, privacy: .public) gaps, final write \(String(describing: write), privacy: .public)")
            guard let self else { return }
            if write != .meetingGone, let notes = meeting.unsavedNotes { keepNotes(notes, meeting.id) }
            closing[meeting.id] = nil
            closed()
            if close.requestsNotes, !quitting { requestNotes(meeting.id) }
            end(close.end)
        }
        closing[meeting.id] = MeetingTask(meeting: meeting, task: task)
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
        let span = CaptureSpan(index: meeting.assembler.currentSpan)
        meeting.span = span
        let startUptime = meeting.startUptime
        var onChunk: [TranscriptSource: @Sendable (AudioCapture.Chunk) -> Void] = [:]
        // Un seul passage par le thread principal par capture : le premier son du Mac qui n'est pas que des zéros.
        let systemSoundSeen = OSAllocatedUnfairLock(initialState: false)
        for source in TranscriptSource.allCases {
            let session = SourceSession(anchorMs: nil)
            meeting.assembler.sessionStarts(atMs: startMs, from: source, in: span.index)
            let route = SourceRoute(session: session)
            span.routes[source] = route
            span.read(transcriber.outputs(audio: session.audio, source: source), source: source) { [weak self] outputs in
                await self?.read(outputs, of: session, from: source, in: span.index, for: meeting, fallbackAnchorMs: startMs)
            }
            onChunk[source] = { [weak self, dictating] chunk in
                if source == .system, !systemSoundSeen.withLock({ $0 }), !chunk.isExactlySilent,
                   systemSoundSeen.withLock({ seen in defer { seen = true }; return !seen }) {
                    Task { @MainActor in
                        Self.note(.soundCaptured)
                        meeting.missesOthers = false
                    }
                }
                let arrivedAtMs = Int(((RecordingClock.now - startUptime) * 1000).rounded())
                // Du silence de la même durée, pas un trou : la session de transcription continue.
                let pcm = source == .microphone && dictating.withLock { $0 } ? Data(count: chunk.pcm.count) : chunk.pcm
                guard let restart = route.deliver(pcm, arrivedAtMs: arrivedAtMs) else { return }
                Task { @MainActor in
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
            meeting.missesOthers = true
        case .unavailableOnThisMacOS, .tapCreationFailed, .deviceLost:
            lose(.system, of: meeting, reason: "Son du Mac perdu")
        }
    }

    /// Ce que la capture a montré de la permission « son du Mac », gardé pour la carte des Réglages.
    private static func note(_ evidence: SystemAudioAccess.Evidence) {
        Preferences.systemAudioAccess = Preferences.systemAudioAccess.after(evidence)
    }

    private func read(_ outputs: AsyncThrowingStream<TranscriberOutput, Error>, of session: SourceSession,
                      from source: TranscriptSource, in span: Int, for meeting: ActiveMeeting, fallbackAnchorMs: Int) async {
        do {
            for try await output in outputs {
                // Une sortie suit toujours un premier morceau, sauf la fin d'un flux où rien n'a été capté.
                if let anchorMs = session.anchor { meeting.assembler.captureStarted(atMs: anchorMs, from: source, in: span) }
                receive(output.shifted(by: session.anchor ?? fallbackAnchorMs), from: source, in: span, for: meeting)
            }
        } catch {
            // Une session que Souffle a cessé d'attendre (`waitForAll`) n'est pas une source perdue : la suivante la remplace.
            guard !Task.isCancelled else { return }
            lose(source, of: meeting, reason: error.localizedDescription)
        }
    }

    /// Capture relancée : rien n'a été capté pendant le trou, la source repart sur une nouvelle session. Ses sorties
    /// attendent la fin de la précédente (ses derniers mots, datés avant le trou, ne passent pas pour des doublons).
    private func reopen(_ source: TranscriptSource, after restart: SourceRoute.Restart, of meeting: ActiveMeeting,
                        in span: CaptureSpan, with transcriber: any MeetingTranscriber) {
        Log.meetings.notice("Capture \(source.rawValue, privacy: .public) restarted after \(restart.toMs - restart.fromMs, privacy: .public) ms without audio")
        meeting.assembler.sessionAwaited(from: source, in: span.index)
        meeting.call.silence()
        span.read(transcriber.outputs(audio: restart.session.audio, source: source), source: source,
                  afterPreviousWithin: Self.previousSessionBudget) { [weak self] outputs in
            guard let self else { return }
            meeting.assembler.sessionStarts(atMs: restart.toMs, from: source, in: span.index)
            meeting.collectGaps()
            // L'ancienne session se reconnectait peut-être : elle est fermée et ne dira jamais qu'elle est revenue.
            if self.isCurrent(span.index, of: meeting) { self.perform(self.machine.handle(.connectionRestored(source))) }
            await self.read(outputs, of: restart.session, from: source, in: span.index, for: meeting, fallbackAnchorMs: restart.toMs)
        }
    }

    private func receive(_ output: TranscriberOutput, from source: TranscriptSource, in span: Int, for meeting: ActiveMeeting) {
        let new = meeting.assembler.apply(output, from: source, in: span)
        meeting.pendingSegments += new
        meeting.collectGaps()
        // Derniers mots d'une réunion close, ou d'avant une pause : l'indicateur montre l'enregistrement en cours.
        guard isCurrent(span, of: meeting) else {
            if !new.isEmpty { meeting.call.transcriptGrew() }
            return
        }
        meeting.call.heard(output, from: source, wrote: !new.isEmpty)
        if output.hasWords { follow(silence.activity(at: Self.now)) }
        switch output {
        case .connectionLost: perform(machine.handle(.connectionLost(source)))
        case .sessionRestarted: perform(machine.handle(.connectionRestored(source)))
        case .event, .settled, .ended: break
        }
    }

    private func isCurrent(_ span: Int, of meeting: ActiveMeeting) -> Bool {
        meeting === active && meeting.assembler.currentSpan == span
    }

    private func lose(_ source: TranscriptSource, of meeting: ActiveMeeting, reason: String) {
        guard meeting === active else { return }
        Log.meetings.error("Source \(source.rawValue, privacy: .public) lost")
        meeting.failureReason = meeting.failureReason ?? reason
        perform(machine.handle(.sourceFailed(source)))
    }

    // MARK: - Silence

    /// Début, reprise ou coupure : ce qui précède ne compte pas comme un silence.
    private func listenAgain() {
        silence = MeetingSilence(at: Self.now, timing: silenceTiming)
        endQuestion = nil
    }

    /// Chaque seconde, sauf en pause et pendant une reconnexion. Écrire ses notes, c'est être
    /// encore en réunion.
    private func watchSilence(of meeting: ActiveMeeting) {
        guard meeting === active, status == .recording else { return }
        if meeting.call.notes != notesSeen {
            notesSeen = meeting.call.notes
            follow(silence.activity(at: Self.now))
        }
        follow(silence.tick(at: Self.now, mayStop: !isInCall() && !meeting.missesOthers))
    }

    private func follow(_ action: MeetingSilence.Action?) {
        switch action {
        case .ask(let stopsAlone):
            Log.meetings.notice("Nobody speaks: end question shown, stops alone \(stopsAlone, privacy: .public)")
            endQuestion = EndQuestion(stopsAlone: stopsAlone)
        case .withdraw: endQuestion = nil
        case .stop:
            Log.meetings.notice("Recording ended after a long silence")
            stop()
        case nil: break
        }
    }

    // MARK: - Horloge

    /// Chaque seconde : durée maximale et temps affiché ; toutes les 5 s, les nouveaux segments et les notes de
    /// l'utilisateur vont sur disque.
    private func startTicker() {
        ticker = Task { [weak self] in
            var count = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, let meeting = self.active else { return }
                count += 1
                self.perform(self.machine.handle(.tick(at: Self.now)))
                self.watchSilence(of: meeting)
                if count % Self.appendInterval == 0 {
                    meeting.appendPending()
                    meeting.saveNotes()
                }
            }
        }
    }

    private static var now: Double { RecordingClock.now }
}

/// Une réunion dont la création ou l'écriture finale est en cours.
private struct MeetingTask {
    let meeting: ActiveMeeting
    let task: Task<Void, Never>
}
