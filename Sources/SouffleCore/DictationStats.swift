import Foundation

/// Statistiques de l'Accueil, calculées à partir des traces de dictée.
public struct DictationStats: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let start: Date
        public let words: Int
    }

    /// Mots dictés sur les 7 derniers jours, aujourd'hui compris.
    public let wordsThisWeek: Int
    public let dictationsThisWeek: Int
    /// Les 7 derniers jours, du plus ancien à aujourd'hui.
    public let days: [Day]
    /// Médiane du délai relâchement → collage sur la semaine, en ms ; nil sans mesure.
    public let medianLatencyMs: Int?

    public init(records: [DictationRecord], now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let starts = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let weekStart = starts.first ?? today
        let week = records.filter { $0.date >= weekStart && $0.date <= now }

        days = starts.map { start in
            let words = week.filter { calendar.isDate($0.date, inSameDayAs: start) }.reduce(0) { $0 + $1.words }
            return Day(start: start, words: words)
        }
        wordsThisWeek = week.reduce(0) { $0 + $1.words }
        dictationsThisWeek = week.count
        medianLatencyMs = Self.median(week.compactMap(\.latencyMs))
    }

    private static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
