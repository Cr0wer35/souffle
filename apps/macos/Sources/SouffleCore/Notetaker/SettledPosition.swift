/// Jusqu'où tout ce qui a été dit dans un flux est écrit, en ms depuis le début du flux : ce qui suit serait un trou s'il
/// s'arrêtait là. N'avance que sur preuve (des mots datés, ou du silence entendu) et survit aux reconnexions : un réseau
/// muet accepte l'audio sans le livrer, et ce que le serveur a reçu n'est pas encore transcrit.
public struct SettledPosition: Equatable, Sendable {
    /// Sans aucun texte pendant ce temps après que le serveur a reçu un passage, rien n'y a été dit.
    private static let quietSeconds = 4.0
    /// Les positions sont arrondies à la milliseconde.
    private static let rounding = 5

    private struct Reception: Equatable {
        let untilMs: Int
        let at: Double
    }

    public private(set) var ms = 0
    /// Le message qui écrit les mots de ce flux ; les autres ne prouvent rien.
    private let written: CommitKind
    private var receivedMs = 0
    /// Le passage dont on attend de savoir si quelqu'un y parle.
    private var unheard: Reception?
    private var lastTextAt = -Double.infinity
    /// Un texte provisoire attend ses mots datés.
    private var isSpeaking = false
    /// Position reçue quand les derniers mots datés sont arrivés.
    private var datedWithReceivedMs: Int?

    public init(written: CommitKind) { self.written = written }

    /// Une connexion s'ouvre ; son premier audio est à `startMs`. Ce qui précède et n'est pas réglé ne peut plus l'être.
    public mutating func opened(atMs startMs: Int) {
        ms = max(ms, startMs)
        receivedMs = startMs
        unheard = nil
        isSpeaking = false
        datedWithReceivedMs = nil
    }

    /// Le serveur a reçu l'audio jusque-là ; `at` : secondes d'une horloge monotone, la même pour tous les appels.
    public mutating func received(untilMs: Int, at: Double) {
        receivedMs = max(receivedMs, untilMs)
        if let passage = unheard, !isSpeaking, at - max(passage.at, lastTextAt) >= Self.quietSeconds {
            ms = max(ms, passage.untilMs)
            unheard = nil
        }
        if unheard == nil, receivedMs > ms { unheard = Reception(untilMs: receivedMs, at: at) }
    }

    /// `startMs` : le début de la connexion d'où vient le message.
    public mutating func apply(_ event: ScribeEvent, from startMs: Int, at: Double) {
        switch (event, written) {
        case (.partial(let text), _) where !text.isEmpty:
            isSpeaking = true
            lastTextAt = at
        case (.committedWithTimestamps(_, let words), .timestamped), (.diarized(_, let words), .diarized):
            if let end = words.compactMap(\.endSeconds).max() { ms = max(ms, startMs + Int(end * 1000)) }
            isSpeaking = false
            lastTextAt = at
            datedWithReceivedMs = receivedMs
        case (.committed, _), (.committedWithTimestamps, _), (.diarized, _):
            lastTextAt = at
        case (.partial, _), (.sessionStarted, _), (.failure, _), (.ignored, _):
            break
        }
    }

    public func isSettled(endMs: Int) -> Bool { ms + Self.rounding >= endMs }
    public func hasReceived(endMs: Int) -> Bool { receivedMs + Self.rounding >= endMs }

    /// Des mots datés sont venus après réception de tout l'audio, et rien d'autre depuis : si le serveur ferme, c'est fini.
    public func hasLastWords(endMs: Int) -> Bool {
        !isSpeaking && datedWithReceivedMs.map { $0 + Self.rounding >= endMs } ?? false
    }
}
