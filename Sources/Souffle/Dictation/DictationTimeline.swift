import Foundation

/// Instants clés d'une dictée, pour savoir où passe le temps. Ne contient que des durées : aucun texte.
struct DictationTimeline: Sendable {
    private let clock = ContinuousClock()
    private let started: ContinuousClock.Instant
    private var released: ContinuousClock.Instant?
    private var transcribed: ContinuousClock.Instant?
    private var formatted: ContinuousClock.Instant?
    private var pasted: ContinuousClock.Instant?

    init() {
        started = clock.now
    }

    mutating func markReleased() { released = clock.now }
    mutating func markTranscribed() { transcribed = clock.now }
    mutating func markFormatted() { formatted = clock.now }
    mutating func markPasted() { pasted = clock.now }

    /// Relâchement de fn → texte collé, en millisecondes : le délai que l'utilisateur ressent.
    var afterReleaseMs: Int? {
        guard let released, let pasted else { return nil }
        return Self.milliseconds(pasted - released)
    }

    /// Appui → relâchement, en millisecondes : le temps de parole.
    var speakingMs: Int? {
        released.map { Self.milliseconds($0 - started) }
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000)
    }

    /// « hold=2140 transcript=+310 format=+720 paste=+540 afterRelease=1570 » (millisecondes).
    var summary: String {
        func ms(_ from: ContinuousClock.Instant?, _ to: ContinuousClock.Instant?) -> String {
            guard let from, let to else { return "-" }
            return String(Self.milliseconds(to - from))
        }
        return [
            "hold=\(ms(started, released))",
            "transcript=+\(ms(released, transcribed))",
            "format=+\(ms(transcribed, formatted))",
            "paste=+\(ms(formatted, pasted))",
            "afterRelease=\(ms(released, pasted))",
        ].joined(separator: " ")
    }
}
