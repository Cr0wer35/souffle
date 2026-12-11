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

    /// « hold=2140 transcript=+310 format=+720 paste=+540 afterRelease=1570 » (millisecondes).
    var summary: String {
        func ms(_ from: ContinuousClock.Instant?, _ to: ContinuousClock.Instant?) -> String {
            guard let from, let to else { return "-" }
            let duration = to - from
            return String(Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000))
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
