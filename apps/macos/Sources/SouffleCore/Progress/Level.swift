import Foundation

/// Niveau gagné aux mots dictés depuis le début. Chaque palier demande un peu plus que le précédent.
public struct Level: Equatable, Sendable {
    /// Mots cumulés pour atteindre chaque niveau : niveau 1 à 0 mot, niveau 2 à 500, etc.
    static let thresholds = [0, 500, 1_500, 3_500, 7_000, 12_000, 20_000, 32_000, 50_000, 75_000, 110_000, 160_000]

    public let number: Int
    /// Mots faits depuis le début du niveau, et mots qu'il demande ; nil au dernier niveau.
    public let wordsIntoLevel: Int
    public let wordsForLevel: Int?

    public init(totalWords: Int) {
        let words = max(0, totalWords)
        let index = Self.thresholds.lastIndex { $0 <= words } ?? 0
        number = index + 1
        wordsIntoLevel = words - Self.thresholds[index]
        wordsForLevel = index + 1 < Self.thresholds.count ? Self.thresholds[index + 1] - Self.thresholds[index] : nil
    }

    /// Avancement dans le niveau, de 0 à 1 ; 1 au dernier niveau.
    public var fraction: Double {
        guard let wordsForLevel else { return 1 }
        return min(1, Double(wordsIntoLevel) / Double(wordsForLevel))
    }
}

/// Objectif du jour, en mots.
public struct DailyGoal: Equatable, Sendable {
    public static let defaultTarget = 300

    public let target: Int
    public let wordsToday: Int

    public init(wordsToday: Int, target: Int = DailyGoal.defaultTarget) {
        self.target = max(1, target)
        self.wordsToday = max(0, wordsToday)
    }

    public var fraction: Double { min(1, Double(wordsToday) / Double(target)) }
    public var isReached: Bool { wordsToday >= target }
}
