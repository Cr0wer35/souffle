import Foundation

/// Statistiques de l'onglet Insights, sur tout l'historique.
public struct DictationInsights: Equatable, Sendable {
    /// Vitesse de frappe de référence pour estimer le temps gagné (moyenne d'un adulte au clavier).
    public static let typingWordsPerMinute = 40.0

    public struct AppShare: Equatable, Sendable {
        public let name: String
        public let words: Int
    }

    public let totalWords: Int
    public let totalDictations: Int
    /// Mots par minute de parole ; nil sans durée mesurée.
    public let wordsPerMinute: Int?
    /// Minutes gagnées par rapport à la frappe, sur les dictées dont la durée est connue.
    public let minutesSaved: Int
    /// Jours consécutifs avec au moins une dictée, jusqu'à aujourd'hui (ou hier, la journée n'étant pas finie).
    public let streakDays: Int
    /// Les 5 apps où l'on dicte le plus, par mots.
    public let topApps: [AppShare]

    public init(records: [DictationRecord], now: Date, calendar: Calendar = .current) {
        totalWords = records.reduce(0) { $0 + $1.words }
        totalDictations = records.count

        let timed = records.filter { ($0.speakingMs ?? 0) > 0 }
        let speakingMinutes = Double(timed.reduce(0) { $0 + ($1.speakingMs ?? 0) }) / 60_000
        let timedWords = Double(timed.reduce(0) { $0 + $1.words })
        wordsPerMinute = speakingMinutes > 0 ? Int((timedWords / speakingMinutes).rounded()) : nil
        minutesSaved = max(0, Int((timedWords / Self.typingWordsPerMinute - speakingMinutes).rounded()))

        streakDays = Self.streak(records.map(\.date), now: now, calendar: calendar)
        topApps = Dictionary(grouping: records, by: { $0.appName ?? "App inconnue" })
            .map { AppShare(name: $0.key, words: $0.value.reduce(0) { $0 + $1.words }) }
            .sorted { $0.words != $1.words ? $0.words > $1.words : $0.name < $1.name }
            .prefix(5)
            .map { $0 }
    }

    private static func streak(_ dates: [Date], now: Date, calendar: Calendar) -> Int {
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day), let yesterday = calendar.date(byAdding: .day, value: -1, to: day) { day = yesterday }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }
}
