/// Dans une app où tout est ignoré depuis 10 minutes (3 suggestions au moins, aucune acceptée), Souffle dit où changer
/// sa correction, une seule fois par app. Il ne change rien lui-même (Mathis, 2026-12-14 : « Suggestion » partout).
public struct CorrectionStepBack: Equatable, Sendable {
    public static let window: Double = 600
    public static let minIgnored = 3

    /// Le premier refus d'une série sans acceptation, et combien depuis.
    private struct Streak: Equatable, Sendable {
        let since: Double
        var count: Int
    }

    /// Apps où c'est déjà dit (minuscules) : retenu d'un lancement à l'autre.
    public private(set) var steppedBack: Set<String>
    private var streaks: [String: Streak] = [:]

    public init(steppedBack: Set<String> = []) {
        self.steppedBack = Set(steppedBack.map { $0.lowercased() })
    }

    /// Une suggestion ignorée dans cette app, à `time` (secondes, horloge monotone). Vrai quand il faut le
    /// dire maintenant ; une seule fois par app.
    public mutating func ignored(in bundleID: String, at time: Double) -> Bool {
        let app = bundleID.lowercased()
        guard !steppedBack.contains(app) else { return false }
        var streak = streaks[app] ?? Streak(since: time, count: 0)
        streak.count += 1
        streaks[app] = streak
        guard streak.count >= Self.minIgnored, time - streak.since >= Self.window else { return false }
        steppedBack.insert(app)
        streaks[app] = nil
        return true
    }

    public mutating func accepted(in bundleID: String) {
        streaks[bundleID.lowercased()] = nil
    }
}
