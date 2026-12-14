import Foundation
import SouffleCore
import os

/// Les deux captures d'une plage d'enregistrement, où va l'audio de chaque source, et les tâches qui lisent leurs
/// transcriptions : une par session, chacune après la précédente de sa source.
@MainActor
final class CaptureSpan {
    /// Sa place parmi les plages de la réunion (`TranscriptAssembler.currentSpan`).
    let index: Int
    let microphone = AudioCapture()
    let system = SystemAudioCapture()
    var routes: [TranscriptSource: SourceRoute] = [:]
    private(set) var readers: [Task<Void, Never>] = []
    private var lastReader: [TranscriptSource: Task<Void, Never>] = [:]
    /// Autour d'une table, personne ne touche au Mac : il ne doit pas s'endormir pendant qu'il écoute.
    private let staysAwake = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Recording a meeting")

    init(index: Int) { self.index = index }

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

    /// Renvoie quand le dernier son de chaque source est arrivé, nil si elle n'en a donné aucun.
    func close() -> [TranscriptSource: Int?] {
        microphone.stop()
        system.stop()
        ProcessInfo.processInfo.endActivity(staysAwake)
        return routes.mapValues { $0.close() }
    }
}

/// Une session de transcription d'une source : son audio et sa place dans la réunion, connue à son premier morceau.
final class SourceSession: Sendable {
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
final class SourceRoute: Sendable {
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

    /// Plus rien n'est envoyé ; la session en cours finit avec ses derniers mots. Renvoie l'arrivée du dernier morceau.
    func close() -> Int? {
        let (session, lastArrivalMs) = state.withLock { state in
            state.closed = true
            return (state.session, state.timeline.lastArrivalMs)
        }
        session.feed.finish()
        return lastArrivalMs
    }
}
