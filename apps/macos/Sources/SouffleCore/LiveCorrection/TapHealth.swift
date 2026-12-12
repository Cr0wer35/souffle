/// Que faire quand macOS désactive le tap clavier.
/// Un dépassement de délai, c'est le clavier qui a attendu Souffle : on abandonne le tap aussitôt, sans jamais le
/// réactiver (c'est la réactivation sans limite qui avait figé le Mac). Une désactivation par l'utilisateur se répare,
/// mais pas plus de quelques fois par minute.
public struct TapHealth: Sendable {
    public enum Reason: Sendable {
        case timeout, userInput
    }

    public enum Verdict: Equatable, Sendable {
        /// À réactiver, seulement si une suggestion est encore affichée.
        case reenableIfArmed
        case giveUp
    }

    private let maxUserInputDisables: Int
    private let window: Double
    private var userInputDisables: [Double] = []
    public private(set) var hasGivenUp = false

    public init(maxUserInputDisables: Int = 3, window: Double = 60) {
        self.maxUserInputDisables = maxUserInputDisables
        self.window = window
    }

    public mutating func disabled(_ reason: Reason, at time: Double) -> Verdict {
        guard !hasGivenUp else { return .giveUp }
        switch reason {
        case .timeout:
            hasGivenUp = true
        case .userInput:
            userInputDisables = userInputDisables.filter { time - $0 < window } + [time]
            hasGivenUp = userInputDisables.count >= maxUserInputDisables
        }
        return hasGivenUp ? .giveUp : .reenableIfArmed
    }
}
