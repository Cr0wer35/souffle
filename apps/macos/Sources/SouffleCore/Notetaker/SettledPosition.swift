/// Jusqu'où tout ce qui a été dit dans un flux est écrit, en ms depuis le début du flux : ce qui suit serait un trou s'il
/// s'arrêtait là. N'avance que sur preuve (des mots datés, ou du silence entendu) et survit aux reconnexions : un réseau
/// muet accepte l'audio sans le livrer, et ce que le serveur a reçu n'est pas encore transcrit.
public struct SettledPosition: Equatable, Sendable {
    /// Sans aucun texte pendant ce temps après que le serveur a reçu un passage, rien n'y a été dit.
    private static let quietSeconds = 4.0
    /// Le serveur traite l'audio par morceaux d'une seconde, deux au début : il n'a pas encore écouté la fin de ce qu'il a
    /// reçu, sauf s'il doit valider tout ce qu'il a.
    private static let unheardMs = 2_000
    /// Les positions sont arrondies à la milliseconde.
    private static let rounding = 5

    /// Un passage que le serveur a écouté, et dont on attend de savoir si quelqu'un y parle.
    private struct Passage: Equatable {
        let untilMs: Int
        let at: Double
    }

    public private(set) var ms = 0
    /// Le message qui écrit les mots de ce flux ; les autres ne prouvent rien.
    private let written: CommitKind
    private var receivedMs = 0
    private var passages: [Passage] = []
    private var lastTextAt = -Double.infinity
    /// Un texte provisoire attend d'être validé.
    private var isSpeaking = false
    /// Phrases validées dont les mots datés ne sont pas arrivés. Ils viennent toujours après, dans le même ordre.
    private var undated = 0

    public init(written: CommitKind) { self.written = written }

    /// Une connexion s'ouvre ; son premier audio est à `startMs`. Ce qui précède et n'est pas réglé ne peut plus l'être.
    public mutating func opened(atMs startMs: Int) {
        ms = max(ms, startMs)
        receivedMs = startMs
        passages = []
        isSpeaking = false
        undated = 0
    }

    /// Le serveur a reçu l'audio jusque-là. `at` : son dernier signe de vie, en secondes d'une horloge monotone, la même
    /// pour tous les appels. Le temps passé depuis ne prouve rien : le réseau est peut-être mort. `isFinal` : il a aussi
    /// reçu le commit de la fin.
    public mutating func received(untilMs: Int, isFinal: Bool = false, at: Double) {
        receivedMs = max(receivedMs, untilMs)
        let awaitsWords = isSpeaking || undated > 0
        if awaitsWords { passages = [] }
        let heardMs = isFinal ? receivedMs : receivedMs - Self.unheardMs
        if heardMs > passages.last?.untilMs ?? ms { passages.append(Passage(untilMs: heardMs, at: at)) }
        guard !awaitsWords, at - lastTextAt >= Self.quietSeconds else { return }
        while let first = passages.first, at - first.at >= Self.quietSeconds {
            ms = max(ms, first.untilMs)
            passages.removeFirst()
        }
    }

    /// `startMs` : le début de la connexion d'où vient le message.
    public mutating func apply(_ event: ScribeEvent, from startMs: Int, at: Double) {
        switch (event, written) {
        case (.partial(let text), _):
            // Vide : le serveur n'a plus rien en attente, ou donne seulement signe de vie.
            isSpeaking = !text.isEmpty
            if isSpeaking { lastTextAt = at }
        case (.committed(let text, _), _):
            isSpeaking = false
            if !text.isEmpty { undated += 1 }
            lastTextAt = at
        case (.committedWithTimestamps(let text, let words), .timestamped), (.diarized(_, let text, let words), .diarized):
            lastTextAt = at
            // Un commit sans texte ne compte pas, sa réponse non plus.
            guard !text.isEmpty || !words.isEmpty else { return }
            if let end = words.compactMap(\.endSeconds).max() { ms = max(ms, startMs + Int(end * 1000)) }
            if undated > 0 { undated -= 1 } else { isSpeaking = false }
        case (.committedWithTimestamps, _), (.diarized, _):
            lastTextAt = at
        case (.sessionStarted, _), (.failure, _), (.ignored, _):
            break
        }
    }

    /// Tout est écrit jusque-là. Des mots datés arrivés après la fin de l'audio ne suffisent pas : ce sont peut-être ceux
    /// de la phrase d'avant.
    public func isSettled(endMs: Int) -> Bool { ms + Self.rounding >= endMs }
    public func hasReceived(endMs: Int) -> Bool { receivedMs + Self.rounding >= endMs }
}
