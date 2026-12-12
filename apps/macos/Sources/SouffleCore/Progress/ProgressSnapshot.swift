import Foundation

/// Ce que Souffle retient pour le jeu : des compteurs, des jours, des noms d'apps et des badges ; jamais de texte.
/// À part de l'historique (limité aux 500 dernières dictées et effaçable) : vider l'historique garde les badges.
public struct ProgressSnapshot: Codable, Equatable, Sendable {
    public private(set) var words = 0
    public private(set) var dictations = 0
    public private(set) var activeDays: Set<DayKey> = []
    public private(set) var apps: Set<String> = []
    /// Mots par jour, pour l'objectif du jour ; seuls les 7 derniers jours sont gardés.
    public private(set) var wordsByDay: [DayKey: Int] = [:]
    public private(set) var unlocked: [Achievement: Date] = [:]

    public init() {}

    /// Ce qu'une dictée a changé, pour célébrer au bon moment.
    public struct Change: Equatable, Sendable {
        public let newAchievements: [Achievement]
        public let goalJustReached: Bool
        public let levelUp: Bool
    }

    /// Compte une dictée. Pur : la date et le calendrier sont donnés, rien n'est lu de l'horloge.
    @discardableResult
    public mutating func record(words count: Int, appName: String?, at date: Date, calendar: Calendar,
                                goal: Int = DailyGoal.defaultTarget) -> Change {
        let day = DayKey(date, calendar: calendar)
        let wasReached = DailyGoal(wordsToday: wordsByDay[day] ?? 0, target: goal).isReached
        let levelBefore = Level(totalWords: words).number

        words += max(0, count)
        dictations += 1
        activeDays.insert(day)
        if let appName, !appName.isEmpty { apps.insert(appName) }
        wordsByDay[day, default: 0] += max(0, count)
        wordsByDay = wordsByDay.filter { $0.key >= Self.oldestKept(from: day, calendar: calendar) }

        let streak = Streak.days(activeDays, now: date, calendar: calendar)
        let hour = calendar.component(.hour, from: date)
        let earned = Achievement.allCases.filter {
            unlocked[$0] == nil && $0.isEarned(by: self, streak: streak, dictationHour: hour)
        }
        earned.forEach { unlocked[$0] = date }

        return Change(newAchievements: earned,
                      goalJustReached: !wasReached && DailyGoal(wordsToday: wordsByDay[day] ?? 0, target: goal).isReached,
                      levelUp: Level(totalWords: words).number > levelBefore)
    }

    public func wordsToday(now: Date, calendar: Calendar) -> Int {
        wordsByDay[DayKey(now, calendar: calendar)] ?? 0
    }

    public func streak(now: Date, calendar: Calendar) -> Int {
        Streak.days(activeDays, now: now, calendar: calendar)
    }

    private static func oldestKept(from day: DayKey, calendar: Calendar) -> DayKey {
        (0..<6).reduce(day) { key, _ in key.previous(calendar: calendar) }
    }
}
