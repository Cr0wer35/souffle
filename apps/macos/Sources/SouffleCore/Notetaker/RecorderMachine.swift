/// Ce que montre l'indicateur d'enregistrement.
public enum RecorderIndicator: Equatable, Sendable {
    case recording
    /// Une transcription a perdu sa connexion et se reconnecte ; l'enregistrement continue.
    case reconnecting
    /// Rien n'est capté ni envoyé, le temps enregistré ne court plus.
    case paused
}

public enum RecorderEvent: Equatable, Sendable {
    /// Clic sur « Prendre des notes » ou « Enregistrer une réunion ».
    case start(platform: CallPlatform?, at: Double)
    /// Clic sur « Arrêter ».
    case stop(at: Double)
    /// Clic sur « Pause ».
    case pause(at: Double)
    /// Clic sur « Reprendre ».
    case resume(at: Double)
    /// L'app d'appel n'utilise plus le micro depuis assez longtemps.
    case callEnded(at: Double)
    /// Appelé régulièrement pendant l'enregistrement, pour la durée maximale.
    case tick(at: Double)
    case connectionLost(TranscriptSource)
    case connectionRestored(TranscriptSource)
    /// Capture ou transcription d'une source perdue pour de bon (micro débranché, reconnexions épuisées).
    case sourceFailed(TranscriptSource)
}

public enum RecorderAction: Equatable, Sendable {
    /// Créer la réunion (statut « en cours »), démarrer les deux captures et les deux transcriptions.
    case startCapture(platform: CallPlatform?)
    case stopCapture
    /// Couper les deux captures et fermer les deux transcriptions, la réunion restant ouverte.
    case pauseCapture
    /// Relancer les deux captures et ouvrir deux nouvelles transcriptions.
    case resumeCapture
    /// Inscrire la pause dans la transcription, entre ces deux instants.
    case markPause(from: Double, to: Double)
    case showIndicator(RecorderIndicator)
    case hideIndicator
    /// Écrire le statut final de la réunion.
    case closeMeeting(MeetingStatus)
    /// Demander les notes à Claude, hors de l'enregistrement.
    case requestNotes
}

/// Démarrage, pause et arrêt d'un enregistrement de réunion. Logique pure : les instants sont fournis par l'appelant
/// (secondes d'une horloge monotone, la même pour tous les appels), comme pour `FnStateMachine`.
/// Les notes sont un travail à part : la machine revient au repos dès la fin de l'enregistrement.
public struct RecorderMachine: Sendable {
    public enum State: Equatable, Sendable {
        case idle
        /// `recordedBefore` : secondes enregistrées avant cette plage (pauses exclues) ; `since` : début de la plage.
        case recording(since: Double, recordedBefore: Double, platform: CallPlatform?, reconnecting: Set<TranscriptSource>)
        /// `recorded` : secondes enregistrées jusqu'à la pause.
        case paused(since: Double, recorded: Double, platform: CallPlatform?)
    }

    public private(set) var state: State = .idle
    /// Filet de sécurité, en temps enregistré : au-delà, l'enregistrement s'arrête comme sur « Arrêter ».
    public let maximumDuration: Double

    public init(maximumDuration: Double = 3 * 3600) {
        self.maximumDuration = maximumDuration
    }

    /// Une réunion est ouverte, en pause comprise.
    public var isRecording: Bool {
        state != .idle
    }

    /// Temps enregistré à l'instant `at`, pauses exclues : ce qu'affiche l'indicateur.
    public func recordedSeconds(at: Double) -> Double {
        switch state {
        case .idle: 0
        case .recording(let since, let before, _, _): before + max(0, at - since)
        case .paused(_, let recorded, _): recorded
        }
    }

    public mutating func handle(_ event: RecorderEvent) -> [RecorderAction] {
        switch state {
        case .idle:
            guard case .start(let platform, let at) = event else { return [] }
            state = .recording(since: at, recordedBefore: 0, platform: platform, reconnecting: [])
            return [.startCapture(platform: platform), .showIndicator(.recording)]
        case .recording(let since, let before, let platform, let reconnecting):
            return whileRecording(event, since: since, before: before, platform: platform, reconnecting: reconnecting)
        case .paused(let since, let recorded, let platform):
            return whilePaused(event, since: since, recorded: recorded, platform: platform)
        }
    }

    private mutating func whileRecording(_ event: RecorderEvent, since: Double, before: Double, platform: CallPlatform?,
                                         reconnecting: Set<TranscriptSource>) -> [RecorderAction] {
        switch event {
        case .stop, .callEnded:
            return finish(.transcribed)
        case .tick(let at):
            return before + at - since >= maximumDuration ? finish(.transcribed) : []
        case .pause(let at):
            state = .paused(since: at, recorded: before + max(0, at - since), platform: platform)
            return [.pauseCapture, .showIndicator(.paused)]
        case .connectionLost(let source):
            var lost = reconnecting
            lost.insert(source)
            state = .recording(since: since, recordedBefore: before, platform: platform, reconnecting: lost)
            return reconnecting.isEmpty ? [.showIndicator(.reconnecting)] : []
        case .connectionRestored(let source):
            var lost = reconnecting
            guard lost.remove(source) != nil else { return [] }
            state = .recording(since: since, recordedBefore: before, platform: platform, reconnecting: lost)
            return lost.isEmpty ? [.showIndicator(.recording)] : []
        case .sourceFailed:
            state = .idle
            return [.stopCapture, .closeMeeting(.interrupted), .hideIndicator]
        case .start, .resume:
            return []
        }
    }

    /// En pause, les captures et les transcriptions sont fermées : leurs événements tardifs sont ignorés, et le
    /// temps ne compte pas pour la durée maximale.
    private mutating func whilePaused(_ event: RecorderEvent, since: Double, recorded: Double,
                                      platform: CallPlatform?) -> [RecorderAction] {
        switch event {
        case .resume(let at):
            state = .recording(since: at, recordedBefore: recorded, platform: platform, reconnecting: [])
            return [.markPause(from: since, to: at), .resumeCapture, .showIndicator(.recording)]
        case .stop(let at), .callEnded(let at):
            return [.markPause(from: since, to: at)] + finish(.transcribed)
        case .start, .pause, .tick, .connectionLost, .connectionRestored, .sourceFailed:
            return []
        }
    }

    private mutating func finish(_ status: MeetingStatus) -> [RecorderAction] {
        state = .idle
        return [.stopCapture, .closeMeeting(status), .hideIndicator, .requestNotes]
    }
}
