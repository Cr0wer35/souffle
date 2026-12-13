import Foundation

/// Ce que le flux de transcription d'une source renvoie : des messages du serveur, et les coupures de connexion.
public enum TranscriberOutput: Equatable, Sendable {
    /// `sessionOffsetMs` : position, dans l'audio de la réunion, du début de la session en cours.
    /// `receivedAtMs` : position de l'audio au moment où le message est arrivé (repli quand le serveur ne date pas).
    case event(ScribeEvent, sessionOffsetMs: Int, receivedAtMs: Int)
    case connectionLost(atMs: Int)
    /// Nouvelle session ; `offsetMs` est la position du premier audio qui lui est envoyé (audio retenu compris).
    case sessionRestarted(offsetMs: Int)
}

extension TranscriberOutput {
    /// Les mêmes positions, décalées de `ms` : un flux daté depuis son propre début, replacé dans la réunion.
    public func shifted(by ms: Int) -> TranscriberOutput {
        switch self {
        case .event(let event, let offset, let received):
            .event(event, sessionOffsetMs: offset + ms, receivedAtMs: received + ms)
        case .connectionLost(let atMs):
            .connectionLost(atMs: atMs + ms)
        case .sessionRestarted(let offsetMs):
            .sessionRestarted(offsetMs: offsetMs + ms)
        }
    }
}

/// Message du serveur qui fait foi pour une source, selon les options de sa session.
public enum CommitKind: Sendable {
    /// `diarize=true` : les mots de `diarized_transcript`, regroupés par locuteur.
    case diarized
    /// `include_timestamps=true` : les mots de `committed_transcript_with_timestamps`.
    case timestamped
    /// Ni l'un ni l'autre : `committed_transcript`, daté à l'arrivée.
    case plain
}

/// Assemble les deux flux (micro et son du Mac) en segments datés, puis en prises de parole.
///
/// Par source, un mot qui commence avant la fin de ce qui a déjà été validé est écarté : l'audio renvoyé
/// après une reconnexion ne produit jamais de texte en double. Les numéros de locuteurs d'une nouvelle
/// session ne sont pas confondus avec ceux de la précédente : le serveur les attribue session par session.
public struct TranscriptAssembler: Sendable {
    private struct Lane: Sendable {
        var committedUntilMs = 0
        var speakerBase = 0
        var highestSpeaker = -1
        var lostAtMs: Int?
    }

    public private(set) var gaps: [TranscriptGap] = []
    private var collected: [TranscriptSegment] = []
    private var lanes: [TranscriptSource: Lane] = [:]
    private let commitKinds: [TranscriptSource: CommitKind]
    /// Marge pour les arrondis des instants : deux mots qui se touchent ne sont pas pris pour un doublon.
    private static let overlapTolerance = 100

    public init(commitKinds: [TranscriptSource: CommitKind] = [.microphone: .timestamped, .system: .diarized]) {
        self.commitKinds = commitKinds
    }

    /// Segments des deux sources, dans l'ordre du temps.
    public var segments: [TranscriptSegment] {
        collected.enumerated()
            .sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }
            .map(\.element)
    }

    public func turns() -> [SpeakerTurn] {
        SpeakerTurn.turns(from: segments)
    }

    /// Prend en compte une sortie du flux d'une source ; renvoie les segments nouveaux, à enregistrer.
    @discardableResult
    public mutating func apply(_ output: TranscriberOutput, from source: TranscriptSource) -> [TranscriptSegment] {
        var lane = lanes[source] ?? Lane()
        defer { lanes[source] = lane }
        switch output {
        case .connectionLost(let atMs):
            lane.lostAtMs = lane.lostAtMs ?? atMs
            return []
        case .sessionRestarted(let offsetMs):
            if let lost = lane.lostAtMs, offsetMs > lost {
                gaps.append(TranscriptGap(source: source, startMs: lost, endMs: offsetMs))
            }
            lane.lostAtMs = nil
            lane.speakerBase = lane.highestSpeaker + 1
            return []
        case .event(let event, let offset, let received):
            let new = segments(from: event, source: source, offset: offset, received: received, lane: &lane)
            collected += new
            return new
        }
    }

    /// Une pause, de `fromMs` à `toMs`, pour les deux sources : un trou de type pause par source. Les sessions de
    /// transcription ont été fermées à la pause : une connexion perdue avant s'arrête là, et les locuteurs des
    /// sessions suivantes sont numérotés à part (T7). Renvoie les trous nouveaux, à enregistrer.
    @discardableResult
    public mutating func markPause(fromMs: Int, toMs: Int) -> [TranscriptGap] {
        var new: [TranscriptGap] = []
        for source in TranscriptSource.allCases {
            var lane = lanes[source] ?? Lane()
            if let lost = lane.lostAtMs, fromMs > lost {
                new.append(TranscriptGap(source: source, startMs: lost, endMs: fromMs))
            }
            lane.lostAtMs = nil
            lane.speakerBase = lane.highestSpeaker + 1
            lanes[source] = lane
            if toMs > fromMs {
                new.append(TranscriptGap(source: source, startMs: fromMs, endMs: toMs, kind: .pause))
            }
        }
        gaps += new
        return new
    }

    private func segments(from event: ScribeEvent, source: TranscriptSource, offset: Int, received: Int,
                          lane: inout Lane) -> [TranscriptSegment] {
        let kind = commitKinds[source] ?? .plain
        let words: [TimedWord]
        switch (event, kind) {
        case (.committed(let text, _), .plain):
            words = [TimedWord(text: text, speaker: nil, startMs: received, endMs: received)]
        case (.committedWithTimestamps(let text, let scribeWords), .timestamped):
            words = scribeWords.isEmpty
                ? [TimedWord(text: text, speaker: nil, startMs: received, endMs: received)]
                : scribeWords.map { TimedWord($0, offset: offset, received: received) }
        case (.diarized(_, let scribeWords), .diarized):
            words = scribeWords.map { TimedWord($0, offset: offset, received: received) }
        default:
            return []
        }
        let fresh = words.filter { $0.startMs + Self.overlapTolerance >= lane.committedUntilMs && !$0.text.isEmpty }
        let built = Self.group(fresh, source: source, lane: &lane)
        if let end = built.map(\.endMs).max() { lane.committedUntilMs = max(lane.committedUntilMs, end) }
        return built
    }

    /// Regroupe des mots consécutifs du même locuteur en segments.
    private static func group(_ words: [TimedWord], source: TranscriptSource, lane: inout Lane) -> [TranscriptSegment] {
        var result: [TranscriptSegment] = []
        for word in words {
            let speaker = source == .microphone ? nil : word.speaker.map { $0 + lane.speakerBase }
            if let speaker { lane.highestSpeaker = max(lane.highestSpeaker, speaker) }
            if var last = result.last, last.speakerIndex == speaker {
                last.text += " " + word.text
                last.endMs = max(last.endMs, word.endMs)
                result[result.count - 1] = last
            } else {
                result.append(TranscriptSegment(source: source, speakerIndex: speaker,
                                                startMs: word.startMs, endMs: word.endMs, text: word.text))
            }
        }
        return result
    }
}

/// Mot daté dans le temps de la réunion.
private struct TimedWord {
    var text: String
    var speaker: Int?
    var startMs: Int
    var endMs: Int

    init(text: String, speaker: Int?, startMs: Int, endMs: Int) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.speaker = speaker
        self.startMs = startMs
        self.endMs = endMs
    }

    init(_ word: ScribeWord, offset: Int, received: Int) {
        let start = word.startSeconds.map { offset + Int(($0 * 1000).rounded()) } ?? received
        let end = word.endSeconds.map { offset + Int(($0 * 1000).rounded()) } ?? start
        self.init(text: word.text, speaker: Self.speakerNumber(word.speakerID), startMs: start, endMs: max(start, end))
    }

    /// « speaker_2 » → 2 ; tout autre libellé, ou aucun, → nil.
    private static func speakerNumber(_ id: String?) -> Int? {
        guard let id, id.hasPrefix("speaker_") else { return nil }
        return Int(id.dropFirst("speaker_".count))
    }
}
