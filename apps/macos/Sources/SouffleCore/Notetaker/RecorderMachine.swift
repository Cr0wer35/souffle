/// Ce que montre l'indicateur d'enregistrement.
public enum RecorderIndicator: Equatable, Sendable {
    case recording
    /// Une transcription a perdu sa connexion et se reconnecte ; l'enregistrement continue.
    case reconnecting
}

public enum RecorderEvent: Equatable, Sendable {
    /// Clic sur « Prendre des notes » ou « Enregistrer une réunion ».
    case start(platform: CallPlatform?, at: Double)
    /// Clic sur « Arrêter ».
    case stop(at: Double)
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
    case showIndicator(RecorderIndicator)
    case hideIndicator
    /// Écrire le statut final de la réunion.
    case closeMeeting(MeetingStatus)
    /// Demander les notes à Claude, hors de l'enregistrement.
    case requestNotes
}

/// Démarrage et arrêt d'un enregistrement de réunion. Logique pure : les instants sont fournis par l'appelant
/// (secondes d'une horloge monotone, la même pour tous les appels), comme pour `FnStateMachine`.
/// Les notes sont un travail à part : la machine revient au repos dès la fin de l'enregistrement.
public struct RecorderMachine: Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case recording(since: Double, platform: CallPlatform?, reconnecting: Set<TranscriptSource>)
    }

    public private(set) var state: State = .idle
    /// Filet de sécurité : au-delà, l'enregistrement s'arrête comme sur « Arrêter ».
    public let maximumDuration: Double

    public init(maximumDuration: Double = 3 * 3600) {
        self.maximumDuration = maximumDuration
    }

    public var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    public mutating func handle(_ event: RecorderEvent) -> [RecorderAction] {
        switch (state, event) {
        case (.idle, .start(let platform, let at)):
            state = .recording(since: at, platform: platform, reconnecting: [])
            return [.startCapture(platform: platform), .showIndicator(.recording)]
        case (.recording, .stop), (.recording, .callEnded):
            return finish(.transcribed)
        case (.recording(let since, _, _), .tick(let at)) where at - since >= maximumDuration:
            return finish(.transcribed)
        case (.recording(let since, let platform, var reconnecting), .connectionLost(let source)):
            let wasClear = reconnecting.isEmpty
            reconnecting.insert(source)
            state = .recording(since: since, platform: platform, reconnecting: reconnecting)
            return wasClear ? [.showIndicator(.reconnecting)] : []
        case (.recording(let since, let platform, var reconnecting), .connectionRestored(let source)):
            guard reconnecting.remove(source) != nil else { return [] }
            state = .recording(since: since, platform: platform, reconnecting: reconnecting)
            return reconnecting.isEmpty ? [.showIndicator(.recording)] : []
        case (.recording, .sourceFailed):
            state = .idle
            return [.stopCapture, .closeMeeting(.interrupted), .hideIndicator]
        default:
            return []
        }
    }

    private mutating func finish(_ status: MeetingStatus) -> [RecorderAction] {
        state = .idle
        return [.stopCapture, .closeMeeting(status), .hideIndicator, .requestNotes]
    }
}
