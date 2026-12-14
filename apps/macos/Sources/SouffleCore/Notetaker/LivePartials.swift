/// Les mots en train d'être dits, montrés en gris sous la transcription en direct. Rien n'en est gardé : une phrase
/// compte quand le serveur la valide.
public struct LivePartials: Equatable, Sendable {
    public struct Words: Equatable, Sendable {
        public let source: TranscriptSource
        public let text: String
    }

    private struct Lane: Equatable, Sendable {
        var text = ""
        /// La phrase montrée est validée ; son texte daté va la remplacer.
        var isCommitted = false
        /// Après une reconnexion, les dernières secondes sont redites au serveur : leurs mots sont déjà écrits.
        var isReplaying = false
    }

    private var lanes: [TranscriptSource: Lane] = [:]

    public init() {}

    /// Une seule ligne, les autres d'abord : sans casque, le micro les entend aussi, et leurs mots passeraient pour « Moi ».
    public var current: Words? {
        for source in [TranscriptSource.system, .microphone] {
            if let text = lanes[source]?.text, !text.isEmpty { return Words(source: source, text: text) }
        }
        return nil
    }

    /// `wrote` : cette sortie a ajouté du texte à la transcription.
    public mutating func apply(_ output: TranscriberOutput, from source: TranscriptSource, wrote: Bool) {
        var lane = lanes[source] ?? Lane()
        switch output {
        case .event(.partial(let text), _, _):
            if !lane.isReplaying { (lane.text, lane.isCommitted) = (text, false) }
        case .event(.committed, _, _):
            lane.isCommitted = true
        case .event(.diarized, _, _), .event(.committedWithTimestamps, _, _):
            if lane.isCommitted { lane.text = "" }
        case .connectionLost, .ended:
            lane.text = ""
        case .sessionRestarted:
            lane = Lane(isReplaying: true)
        case .event, .settled:
            break
        }
        if wrote { lane.isReplaying = false }
        lanes[source] = lane
    }

    /// Une pause, la fin, ou une capture relancée.
    public mutating func clear() {
        lanes = [:]
    }
}
