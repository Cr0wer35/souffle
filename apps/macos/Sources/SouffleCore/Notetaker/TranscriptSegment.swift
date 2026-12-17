/// D'où vient l'audio : le micro (l'utilisateur) ou le son du Mac (les autres participants).
public enum TranscriptSource: String, Codable, Sendable, CaseIterable {
    case microphone
    case system
}

/// Un passage transcrit et validé par le serveur. Les instants sont en millisecondes depuis le début de la réunion.
/// Forme écrite telle quelle sur disque : texte court pour la source, entier facultatif pour le locuteur.
public struct TranscriptSegment: Codable, Equatable, Sendable {
    public var source: TranscriptSource
    /// Numéro du locuteur distant dans sa session de transcription ; nil pour le micro ou un locuteur non reconnu.
    public var speakerIndex: Int?
    public var startMs: Int
    public var endMs: Int
    public var text: String

    public init(source: TranscriptSource, speakerIndex: Int? = nil, startMs: Int, endMs: Int, text: String) {
        self.source = source
        self.speakerIndex = speakerIndex
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }

    /// Mots du segment : la règle de compte commune à tous les stockages.
    public var wordCount: Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}

/// Une prise de parole : segments consécutifs du même locuteur, réunis.
public struct SpeakerTurn: Equatable, Sendable {
    public var source: TranscriptSource
    public var speakerIndex: Int?
    public var startMs: Int
    public var endMs: Int
    public var text: String

    public init(source: TranscriptSource, speakerIndex: Int?, startMs: Int, endMs: Int, text: String) {
        self.source = source
        self.speakerIndex = speakerIndex
        self.startMs = startMs
        self.endMs = endMs
        self.text = text
    }

    /// « Moi » (la voix 1), puis « Voix 2 », « Voix 3 »… pour les autres ; « Voix ? » quand la voix n'a pas été
    /// reconnue.
    public var label: String {
        if source == .microphone { return "Moi" }
        return speakerIndex.map { "Voix \($0 + 2)" } ?? "Voix\u{00A0}?"
    }

    /// Le nom donné à cette voix pour la réunion, sinon `label`.
    public func label(names: [Int: String]) -> String {
        guard source == .system, let speakerIndex, let name = names[speakerIndex] else { return label }
        return name
    }

    /// Ce que montre sa pastille : l'initiale du nom donné, sinon le numéro de la voix.
    public func badge(names: [Int: String] = [:]) -> String {
        let name = label(names: names)
        let isNumbered = name == label && source == .system
        return isNumbered ? name.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? "?" : name.prefix(1).uppercased()
    }

    /// Les mots à partir desquels une phrase finie ferme un paragraphe.
    private static let paragraphWords = 40

    /// Le texte en paragraphes, coupé aux fins de phrase. Un paragraphe fermé ne bouge plus quand la suite arrive.
    public var paragraphs: [String] {
        var paragraphs: [[Substring]] = [[]]
        for word in text.split(separator: " ") {
            paragraphs[paragraphs.count - 1].append(word)
            let ends = word.last { !"»”\")\u{00A0}\u{202F}".contains($0) }.map(".?!…".contains) == true
            if ends, paragraphs[paragraphs.count - 1].count >= Self.paragraphWords { paragraphs.append([]) }
        }
        return paragraphs.filter { !$0.isEmpty }.map { $0.joined(separator: " ") }
    }

    /// Les prises de parole, sans l'écho des haut-parleurs dans le micro.
    public static func withoutEcho(_ segments: [TranscriptSegment]) -> [SpeakerTurn] {
        turns(from: EchoFilter.withoutEcho(segments))
    }

    /// Réunit les segments consécutifs (dans l'ordre donné) d'un même locuteur.
    public static func turns(from segments: [TranscriptSegment]) -> [SpeakerTurn] {
        segments.reduce(into: []) { turns, segment in
            if var last = turns.last, last.source == segment.source, last.speakerIndex == segment.speakerIndex {
                last.endMs = max(last.endMs, segment.endMs)
                last.text += " " + segment.text
                turns[turns.count - 1] = last
            } else {
                turns.append(SpeakerTurn(source: segment.source, speakerIndex: segment.speakerIndex,
                                         startMs: segment.startMs, endMs: segment.endMs, text: segment.text))
            }
        }
    }
}

/// Passage de la réunion resté sans transcription pour une source.
public struct TranscriptGap: Codable, Equatable, Sendable {
    /// Pourquoi. Valeur brute courte : elle est écrite telle quelle sur disque.
    public enum Kind: String, Codable, Sendable {
        /// Connexion perdue plus longtemps que l'audio retenu pour la reprise.
        case connection
        /// Pause demandée : rien n'a été capté ni envoyé.
        case pause
    }

    public var source: TranscriptSource
    public var startMs: Int
    public var endMs: Int
    public var kind: Kind

    public init(source: TranscriptSource, startMs: Int, endMs: Int, kind: Kind = .connection) {
        self.source = source
        self.startMs = startMs
        self.endMs = endMs
        self.kind = kind
    }
}
