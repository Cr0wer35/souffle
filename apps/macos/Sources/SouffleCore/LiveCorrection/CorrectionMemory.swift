import Foundation

/// Ce que la correction en direct retient des refus : combien de fois chaque mot tapé a été laissé sans correction.
/// Deux refus, et ce mot n'est plus proposé ; l'accepter une fois remet son compte à zéro. Reste sur ce Mac.
public struct CorrectionMemory: Equatable, Sendable {
    public static let ignoredTimesBeforeSilence = 2

    /// Par mot tapé, en minuscules.
    public private(set) var ignoredCounts: [String: Int]

    public init(ignoredCounts: [String: Int] = [:]) {
        self.ignoredCounts = ignoredCounts
    }

    /// Une suggestion vue puis laissée : chacun de ses mots compte une fois.
    public mutating func ignored(_ spans: [CorrectionSpan]) {
        for key in Set(spans.map { Self.key($0.from) }) where !key.isEmpty {
            ignoredCounts[key, default: 0] += 1
        }
    }

    public mutating func accepted(_ spans: [CorrectionSpan]) {
        for span in spans { ignoredCounts[Self.key(span.from)] = nil }
    }

    public func isSilenced(_ typed: String) -> Bool {
        ignoredCounts[Self.key(typed), default: 0] >= Self.ignoredTimesBeforeSilence
    }

    private static func key(_ typed: String) -> String {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
