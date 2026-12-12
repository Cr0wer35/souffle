import Foundation

/// Les mots que la correction en direct a appris, gardés sur ce Mac : les refus par mot (`CorrectionMemory`) et les
/// « Mots à laisser tels quels » (clic droit, « Ne plus corriger »), que seul `CorrectionFilter` lit ; jamais envoyés.
/// Ce sont des mots tapés : 200 au plus chacun, et effacer l'historique ou ses textes les efface.
public struct LearnedWords {
    public static let limit = 200

    private static let memoryKey = "liveCorrectionIgnoredWords"
    private static let keptKey = "liveCorrectionKeptWords"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var memory: CorrectionMemory {
        guard let data = defaults.data(forKey: Self.memoryKey) else { return CorrectionMemory() }
        return (try? JSONDecoder().decode(CorrectionMemory.self, from: data)) ?? CorrectionMemory()
    }

    public func save(_ memory: CorrectionMemory) {
        defaults.set(try? JSONEncoder().encode(memory), forKey: Self.memoryKey)
    }

    /// Du plus ancien au plus récent.
    public var kept: [String] {
        defaults.stringArray(forKey: Self.keptKey) ?? []
    }

    /// Le mot devient le plus récent ; au-delà de 200, le plus ancien part.
    public func keep(_ word: String) {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        let list = kept.filter { $0.caseInsensitiveCompare(word) != .orderedSame } + [word]
        defaults.set(Array(list.suffix(Self.limit)), forKey: Self.keptKey)
    }

    public func unkeep(_ word: String) {
        defaults.set(kept.filter { $0 != word }, forKey: Self.keptKey)
    }

    public var isEmpty: Bool {
        memory.entries.isEmpty && kept.isEmpty
    }

    /// Avec l'historique ou ses textes : rien ne reste.
    public func clear() {
        defaults.removeObject(forKey: Self.memoryKey)
        defaults.removeObject(forKey: Self.keptKey)
    }
}
