import Foundation

/// Ce que le flux de transcription d'une source renvoie. Les positions comptent depuis le début du flux, en ms.
public enum TranscriberOutput: Equatable, Sendable {
    /// `sessionOffsetMs` : position du début de la session en cours.
    /// `receivedAtMs` : position de l'audio au moment où le message est arrivé (repli quand le serveur ne date pas).
    case event(ScribeEvent, sessionOffsetMs: Int, receivedAtMs: Int)
    case connectionLost
    /// Nouvelle session ; `offsetMs` est la position du premier audio qui lui est envoyé (audio retenu compris).
    case sessionRestarted(offsetMs: Int)
    /// Tout ce qui a été dit jusque-là est écrit.
    case settled(untilMs: Int)
    /// L'audio est fini et tout ce qui a été dit est écrit. Un flux qui se termine sans l'avoir dit laisse un trou.
    case ended
}

extension TranscriberOutput {
    /// Quelqu'un parle : des mots, même pas encore sûrs.
    public var hasWords: Bool {
        guard case .event(let event, _, _) = self else { return false }
        return switch event {
        case .partial(let text), .committed(let text, _), .committedWithTimestamps(let text, _), .diarized(_, let text, _):
            text.contains { $0.isLetter || $0.isNumber }
        case .sessionStarted, .failure, .ignored: false
        }
    }

    /// Les mêmes positions, décalées de `ms` : un flux daté depuis son propre début, replacé dans la réunion.
    public func shifted(by ms: Int) -> TranscriberOutput {
        switch self {
        case .event(let event, let offset, let received):
            .event(event, sessionOffsetMs: offset + ms, receivedAtMs: received + ms)
        case .sessionRestarted(let offsetMs):
            .sessionRestarted(offsetMs: offsetMs + ms)
        case .settled(let untilMs):
            .settled(untilMs: untilMs + ms)
        case .connectionLost, .ended:
            self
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

    /// Celui d'une réunion (`ElevenLabsRequest`). Le serveur peut envoyer les autres aussi : ils n'écrivent rien.
    public static func inMeeting(_ source: TranscriptSource) -> CommitKind {
        switch source {
        case .microphone: .timestamped
        case .system: .diarized
        }
    }
}

/// Assemble les deux flux (micro et son du Mac) en segments datés, puis en prises de parole.
///
/// Une réunion est une suite de plages, séparées par les pauses ; chaque sortie dit la sienne, car les derniers mots d'une
/// plage peuvent arriver après les premiers de la suivante. Dans une plage, un mot qui commence avant la fin de ce qui a
/// déjà été validé est écarté : l'audio renvoyé après une reconnexion ne produit jamais de texte en double.
public struct TranscriptAssembler: Sendable {
    /// Une source, dans une plage.
    private struct Span: Sendable {
        /// Fin de la plage, connue à la pause.
        var endMs: Int?
        /// Tout ce qui a été dit jusque-là est écrit ou déjà dans un trou.
        var settledMs: Int
        /// Une session est ouverte et n'a pas dit avoir tout rendu.
        var isOpen = false
        /// Captures relancées dont la session attend la fin de la précédente.
        var waiting = 0
        /// La capture s'est tue avant la fin de la plage (casque retiré, son du Mac perdu) : rien n'a été entendu depuis.
        var unheardFromMs: Int?
        var committedUntilMs = 0
        /// Les numéros donnés aux voix de la session en cours : le serveur recompte les siennes à chaque session, deux
        /// sessions ne partagent donc jamais un numéro.
        var voices: [Int: Int] = [:]

        var owesWords: Bool { isOpen || waiting > 0 }
    }

    private struct Lane: Sendable {
        var spans = [Span(settledMs: 0)]
        var voiceCount = 0
    }

    public private(set) var gaps: [TranscriptGap] = []
    private var collected: [TranscriptSegment] = []
    private var lanes: [TranscriptSource: Lane] = [:]
    private let commitKinds: [TranscriptSource: CommitKind]
    /// Marge pour les arrondis des instants : deux mots qui se touchent ne sont pas pris pour un doublon.
    private static let overlapTolerance = 100
    private static let shortestGap = 150
    /// Le son du Mac commence jusqu'à deux secondes après le micro : ce retard est normal, il n'est pas annoncé.
    private static let latestStartMs = 2_000
    /// La dernière plage, à donner aux sorties de ses sessions.
    public private(set) var currentSpan = 0

    public init(commitKinds: [TranscriptSource: CommitKind] = [:]) {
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

    /// Une session commence à `startMs`, dans la plage en cours ou après une capture relancée (`sessionAwaited`). Ce que la
    /// précédente n'a pas rendu ne viendra plus.
    public mutating func sessionStarts(atMs startMs: Int, from source: TranscriptSource, in span: Int) {
        withSpan(span, of: source) { span, gaps in
            if span.waiting > 0 { span.waiting -= 1 }
            span.isOpen = true
            Self.restart(&span, atMs: startMs, from: source, gaps: &gaps)
        }
    }

    /// La capture a été relancée : une autre session suivra, même si la réunion s'arrête avant.
    public mutating func sessionAwaited(from source: TranscriptSource, in span: Int) {
        withSpan(span, of: source) { span, _ in span.waiting += 1 }
    }

    /// Le premier son de la session a été capté à `atMs` : le retard normal d'une capture n'est pas un trou, un plus long si.
    public mutating func captureStarted(atMs: Int, from source: TranscriptSource, in span: Int) {
        withSpan(span, of: source) { span, gaps in
            if atMs - span.settledMs > Self.latestStartMs { Self.addGap(from: span.settledMs, to: atMs, of: source, to: &gaps) }
            span.settledMs = max(span.settledMs, atMs)
        }
    }

    /// La plage se ferme à `atMs` ; son dernier morceau est arrivé à `lastSoundMs`, nil si rien n'a été capté.
    public mutating func captureEnded(atMs: Int, lastSoundMs: Int?, from source: TranscriptSource, in span: Int) {
        withSpan(span, of: source) { span, _ in
            let (heardMs, normal) = lastSoundMs.map { ($0, AudioTimeline.holeThresholdMs) } ?? (span.settledMs, Self.latestStartMs)
            if atMs - heardMs > normal { span.unheardFromMs = heardMs }
        }
    }

    /// Prend en compte une sortie du flux d'une source ; renvoie les segments nouveaux, à enregistrer. `span` : la plage où
    /// sa session a été ouverte ; la plage en cours si rien n'est dit.
    @discardableResult
    public mutating func apply(_ output: TranscriberOutput, from source: TranscriptSource, in span: Int? = nil) -> [TranscriptSegment] {
        let index = span ?? currentSpan
        switch output {
        case .connectionLost:
            return []
        case .sessionRestarted(let offsetMs):
            withSpan(index, of: source) { span, gaps in Self.restart(&span, atMs: offsetMs, from: source, gaps: &gaps) }
            return []
        case .settled(let untilMs):
            withSpan(index, of: source) { span, _ in span.settledMs = max(span.settledMs, untilMs) }
            return []
        case .ended:
            withSpan(index, of: source) { span, _ in span.isOpen = false }
            return []
        case .event(let event, let offset, let received):
            var lane = lanes[source] ?? Lane()
            let new = segments(from: event, source: source, offset: offset, received: received,
                               span: &lane.spans[index], voiceCount: &lane.voiceCount)
            lanes[source] = lane
            collected += new
            return new
        }
    }

    /// Une pause, de `fromMs` à `toMs`, pour les deux sources : un trou de type pause par source, et une nouvelle plage. Ce
    /// que la plage d'avant n'a pas encore rendu peut encore venir : son trou s'écrit à la fin (`markEnd`).
    /// Renvoie les trous nouveaux, à enregistrer.
    @discardableResult
    public mutating func markPause(fromMs: Int, toMs: Int) -> [TranscriptGap] {
        for source in TranscriptSource.allCases {
            var lane = lanes[source] ?? Lane()
            lane.spans[currentSpan].endMs = fromMs
            lane.spans.append(Span(settledMs: toMs))
            lanes[source] = lane
        }
        currentSpan += 1
        guard toMs > fromMs else { return [] }
        let new = TranscriptSource.allCases.map { TranscriptGap(source: $0, startMs: fromMs, endMs: toMs, kind: .pause) }
        gaps += new
        return new
    }

    /// La réunion est finie à `atMs` : une session qui n'a pas tout rendu, ou une capture qui s'est tue, laisse un trou
    /// jusqu'à la fin de sa plage, au lieu de mots qui manquent sans que rien ne le dise.
    public mutating func markEnd(atMs: Int) {
        for source in TranscriptSource.allCases {
            for index in (lanes[source] ?? Lane()).spans.indices {
                withSpan(index, of: source) { span, gaps in
                    let endMs = span.endMs ?? atMs
                    if let missingFromMs = span.owesWords ? span.settledMs : span.unheardFromMs {
                        Self.addGap(from: missingFromMs, to: endMs, of: source, to: &gaps)
                    }
                    (span.isOpen, span.waiting, span.unheardFromMs) = (false, 0, nil)
                }
            }
        }
    }

    private mutating func withSpan(_ index: Int, of source: TranscriptSource, _ change: (inout Span, inout [TranscriptGap]) -> Void) {
        var lane = lanes[source] ?? Lane()
        change(&lane.spans[index], &gaps)
        lanes[source] = lane
    }

    /// Plus court qu'un mot, ce n'est que l'écart entre l'horloge et le premier morceau d'audio.
    private static func addGap(from startMs: Int, to endMs: Int, of source: TranscriptSource, to gaps: inout [TranscriptGap]) {
        guard endMs - startMs > shortestGap else { return }
        gaps.append(TranscriptGap(source: source, startMs: startMs, endMs: endMs))
    }

    private static func restart(_ span: inout Span, atMs startMs: Int, from source: TranscriptSource, gaps: inout [TranscriptGap]) {
        addGap(from: span.settledMs, to: startMs, of: source, to: &gaps)
        span.settledMs = max(span.settledMs, startMs)
        span.voices = [:]
    }

    private func segments(from event: ScribeEvent, source: TranscriptSource, offset: Int, received: Int,
                          span: inout Span, voiceCount: inout Int) -> [TranscriptSegment] {
        let kind = commitKinds[source] ?? .inMeeting(source)
        let words: [TimedWord]
        switch (event, kind) {
        case (.committed(let text, _), .plain):
            words = [TimedWord(text: text, arrivedAtMs: received)]
        case (.committedWithTimestamps(let text, let scribeWords), .timestamped), (.diarized(_, let text, let scribeWords), .diarized):
            words = scribeWords.isEmpty
                ? [TimedWord(text: text, arrivedAtMs: received)]
                : TimedWord.placed(scribeWords, offset: offset, received: received)
        default:
            return []
        }
        let committedUntilMs = span.committedUntilMs
        let fresh = words.filter { $0.startMs + Self.overlapTolerance >= committedUntilMs && !$0.text.isEmpty }
        let built = Self.group(fresh, source: source) { voice in
            if let known = span.voices[voice] { return known }
            defer { voiceCount += 1 }
            span.voices[voice] = voiceCount
            return voiceCount
        }
        // Un instant d'arrivée est en retard sur la parole : il ferait passer la phrase suivante pour un doublon.
        if let end = fresh.filter(\.isDated).map(\.endMs).max() { span.committedUntilMs = max(span.committedUntilMs, end) }
        return built
    }

    /// Regroupe des mots consécutifs du même locuteur en segments. `number` : le numéro d'une voix de la session.
    private static func group(_ words: [TimedWord], source: TranscriptSource, number: (Int) -> Int) -> [TranscriptSegment] {
        var result: [TranscriptSegment] = []
        for word in words {
            let speaker = source == .microphone ? nil : word.speaker.map(number)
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
    /// Le serveur a donné son instant.
    var isDated: Bool

    /// Un texte que le serveur ne date pas : placé à son arrivée.
    init(text: String, arrivedAtMs: Int) {
        self.init(text: text, speaker: nil, startMs: arrivedAtMs, endMs: arrivedAtMs, isDated: false)
    }

    private init(text: String, speaker: Int?, startMs: Int, endMs: Int, isDated: Bool) {
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.speaker = speaker
        self.startMs = startMs
        self.endMs = endMs
        self.isDated = isDated
    }

    /// Les mots d'une réponse ; un mot sans instant suit celui d'avant.
    static func placed(_ words: [ScribeWord], offset: Int, received: Int) -> [TimedWord] {
        var previousEndMs: Int?
        return words.map { word in
            let dated = word.startSeconds.map { offset + Int(($0 * 1000).rounded()) }
            let start = dated ?? previousEndMs ?? received
            let end = max(start, word.endSeconds.map { offset + Int(($0 * 1000).rounded()) } ?? start)
            if dated != nil { previousEndMs = end }
            return TimedWord(text: word.text, speaker: speakerNumber(word.speakerID), startMs: start, endMs: end, isDated: dated != nil)
        }
    }

    /// « speaker_2 » → 2 ; tout autre libellé, ou aucun, → nil.
    private static func speakerNumber(_ id: String?) -> Int? {
        guard let id, id.hasPrefix("speaker_") else { return nil }
        return Int(id.dropFirst("speaker_".count))
    }
}
