import Foundation

/// Ce que la correction en direct retient des refus : combien de fois chaque mot tapé a été laissé sans correction.
/// Deux refus, et ce mot n'est plus proposé ; l'accepter une fois remet son compte à zéro. Ce sont des mots tapés :
/// 200 au plus, les plus anciens partent, et tout part avec l'historique (`LearnedWords.clear`).
public struct CorrectionMemory: Equatable, Sendable, Codable {
    public struct Entry: Equatable, Sendable, Codable {
        /// Le mot tapé, en minuscules.
        public let word: String
        public var count: Int
    }

    public static let ignoredTimesBeforeSilence = 2
    public static let limit = 200

    /// Du plus ancien au plus récent.
    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    /// Une suggestion vue puis laissée : chacun de ses mots compte une fois, et devient le plus récent.
    public mutating func ignored(_ spans: [CorrectionSpan]) {
        var seen = Set<String>()
        for key in spans.map({ Self.key($0.from) }) where !key.isEmpty && seen.insert(key).inserted {
            let count = entries.first { $0.word == key }?.count ?? 0
            entries.removeAll { $0.word == key }
            entries.append(Entry(word: key, count: count + 1))
        }
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
    }

    public mutating func accepted(_ spans: [CorrectionSpan]) {
        let keys = Set(spans.map { Self.key($0.from) })
        entries.removeAll { keys.contains($0.word) }
    }

    public func isSilenced(_ typed: String) -> Bool {
        let key = Self.key(typed)
        return (entries.first { $0.word == key }?.count ?? 0) >= Self.ignoredTimesBeforeSilence
    }

    private static func key(_ typed: String) -> String {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
