import Foundation

/// Ce que les écrans montrent : le dernier total du compte et ce que ce Mac n'a pas encore envoyé, additionnés. La série,
/// le niveau, l'objectif du jour et les badges se mesurent là, jamais sur ce Mac seul.
/// Côté app, ne pas écrire ce nom dans un fichier qui importe SwiftUI : il y a aussi un `ProgressView`.
public struct ProgressView: Equatable, Sendable {
    public let words: Int
    public let dictations: Int
    /// Les jours dont les nombres sont connus ; `[0, 0]` pour un jour actif sans compte connu.
    let days: [DayKey: ProgressCounts]
    public let activeDays: Set<DayKey>
    /// Avec un total, son nombre seul : une app de ce Mac peut déjà y être, envoyée par un autre, et seul le serveur le
    /// sait ; elle compte au total suivant. Sans total, les apps de ce Mac.
    public let appCount: Int
    public let unlocked: [Achievement: Date]
    let styles: [AppStyle: ProgressCounts]

    public init(total: ProgressTotal?, batches: [ProgressBatch]) {
        var days = Self.days(of: total)
        var styles = Dictionary(uniqueKeysWithValues: (total?.styles ?? [:]).compactMap { key, counts in
            AppStyle(rawValue: key).map { ($0, counts) }
        })
        var unlocked = Dictionary(uniqueKeysWithValues: (total?.badges ?? [:]).compactMap { key, date in
            Achievement(rawValue: key).map { ($0, date) }
        })
        for batch in batches {
            days.merge(batch.days, uniquingKeysWith: +)
            styles.merge(batch.styles, uniquingKeysWith: +)
            unlocked.merge(batch.badges, uniquingKeysWith: min)
        }
        let older = (total?.olderDays ?? []).flatMap { run in
            DayKey(text: run.first).map { $0.run(of: run.length) } ?? []
        }
        let counts = batches.map(\.counts).reduce(ProgressCounts(words: total?.words ?? 0, dictations: total?.dictations ?? 0), +)
        words = counts.words
        dictations = counts.dictations
        self.days = days
        activeDays = Set(days.keys).union(older)
        appCount = total?.apps ?? batches.reduce(into: Set<String>()) { $0.formUnion($1.apps) }.count
        self.unlocked = unlocked
        self.styles = styles
    }

    private static func days(of total: ProgressTotal?) -> [DayKey: ProgressCounts] {
        Dictionary((total?.days ?? [:]).compactMap { key, counts in DayKey(text: key).map { ($0, counts) } },
                   uniquingKeysWith: +)
    }

    public func wordsToday(now: Date, calendar: Calendar) -> Int {
        days[DayKey(now, calendar: calendar)]?.words ?? 0
    }

    public func streak(now: Date, calendar: Calendar) -> Int {
        Streak.days(activeDays, now: now, calendar: calendar)
    }

    public func longestStreak(calendar: Calendar) -> Int {
        Streak.longest(activeDays, calendar: calendar)
    }

    public func isStreakWaiting(now: Date, calendar: Calendar) -> Bool {
        Streak.isWaiting(activeDays, now: now, calendar: calendar)
    }

    /// Un jour actif dont les mots ne sont pas connus compte au plus bas niveau : le calendrier montre qu'on a dicté ce
    /// jour-là, sans inventer combien. Les dictées d'un jour ne sont montrées que si elles sont connues.
    public func activity(weeks: Int, now: Date, calendar: Calendar) -> ActivityCalendar {
        var words = days.compactMapValues { $0.words > 0 ? $0.words : nil }
        for day in activeDays where words[day] == nil { words[day] = 1 }
        let dictations = days.compactMapValues { $0.dictations > 0 ? $0.dictations : nil }
        return ActivityCalendar(words: words, dictations: dictations, weeks: weeks, now: now, calendar: calendar)
    }

    public var usage: UsageByStyle {
        UsageByStyle(counts: styles.mapValues(\.dictations))
    }
}
