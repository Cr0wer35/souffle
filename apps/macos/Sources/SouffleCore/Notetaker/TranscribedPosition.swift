/// Jusqu'où une session de transcription a fait son travail, en ms dans le flux d'une source : ce qui suit serait perdu si
/// elle tombait maintenant. L'audio envoyé ne suffit pas : un réseau muet l'accepte sans jamais le livrer, et une phrase
/// commencée n'est écrite qu'une fois validée.
public struct TranscribedPosition: Equatable, Sendable {
    /// Un texte provisoire arrive un peu après le début de ce qu'il transcrit : avant lui, rien ne dit qu'on parle.
    private static let partialDelayMs = 2_000

    private let startMs: Int
    private var confirmedMs: Int
    /// Fin du dernier mot validé.
    private var committedMs: Int
    /// Début de ce qui a été dit et pas encore validé.
    private var pendingFromMs: Int?

    /// `startMs` : le premier audio de la session ; `pendingFromMs` : ce que la session d'avant a laissé sans le valider.
    public init(startMs: Int, pendingFromMs: Int? = nil) {
        self.startMs = startMs
        confirmedMs = startMs
        committedMs = startMs
        self.pendingFromMs = pendingFromMs.map { max($0, startMs) }
    }

    /// Où commencerait le trou si la session tombait maintenant.
    public var lostAtMs: Int { pendingFromMs ?? undecidedFromMs }

    private var undecidedFromMs: Int { max(committedMs, confirmedMs - Self.partialDelayMs) }

    /// Le serveur a reçu l'audio jusque-là.
    public mutating func confirm(untilMs: Int) {
        confirmedMs = max(confirmedMs, untilMs)
    }

    public mutating func apply(_ event: ScribeEvent) {
        switch event {
        case .partial(let text) where !text.isEmpty && pendingFromMs == nil:
            pendingFromMs = undecidedFromMs
        case .committedWithTimestamps(_, let words), .diarized(_, let words):
            if let end = words.compactMap(\.endSeconds).max() { committedMs = max(committedMs, startMs + Int(end * 1000)) }
            pendingFromMs = nil
        case .committed:
            pendingFromMs = nil
        case .partial, .sessionStarted, .failure, .ignored:
            break
        }
    }
}
