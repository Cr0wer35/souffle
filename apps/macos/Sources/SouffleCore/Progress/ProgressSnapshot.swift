import Foundation

/// Ce que Souffle retient pour le jeu : des compteurs, des jours, des noms d'apps et des badges ; jamais de texte.
/// À part de l'historique (limité aux 500 dernières dictées et effaçable) : vider l'historique garde les badges.
public struct ProgressSnapshot: Codable, Equatable, Sendable {
    public private(set) var words = 0
    public private(set) var dictations = 0
    public private(set) var activeDays: Set<DayKey> = []
    public private(set) var apps: Set<String> = []
    /// Mots par jour, pour l'objectif du jour et le calendrier d'activité ; seuls les 371 derniers jours (53 semaines)
    /// sont gardés, les plus anciens ne restent que dans `activeDays`.
    public private(set) var wordsByDay: [DayKey: Int] = [:]
    /// Dictées par jour, gardées comme `wordsByDay` ; vide pour les jours d'avant cette version.
    public private(set) var dictationsByDay: [DayKey: Int] = [:]
    public private(set) var unlocked: [Achievement: Date] = [:]
    /// Mots et dictées par style d'app (messages, e-mails, prompts…), pour l'usage par type d'app.
    public private(set) var wordsByStyle: [AppStyle: Int] = [:]
    public private(set) var dictationsByStyle: [AppStyle: Int] = [:]

    static let daysOfWordsKept = 371

    public init() {}

    // Les fichiers d'avant les styles n'ont pas ces compteurs : ils se lisent avec des compteurs vides.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        words = try container.decode(Int.self, forKey: .words)
        dictations = try container.decode(Int.self, forKey: .dictations)
        activeDays = try container.decode(Set<DayKey>.self, forKey: .activeDays)
        apps = try container.decode(Set<String>.self, forKey: .apps)
        wordsByDay = try container.decode([DayKey: Int].self, forKey: .wordsByDay)
        unlocked = try container.decode([Achievement: Date].self, forKey: .unlocked)
        wordsByStyle = try container.decodeIfPresent([AppStyle: Int].self, forKey: .wordsByStyle) ?? [:]
        dictationsByStyle = try container.decodeIfPresent([AppStyle: Int].self, forKey: .dictationsByStyle) ?? [:]
        dictationsByDay = try container.decodeIfPresent([DayKey: Int].self, forKey: .dictationsByDay) ?? [:]
    }

    /// Ce qu'une dictée a changé, pour célébrer au bon moment.
    public struct Change: Equatable, Sendable {
        public let newAchievements: [Achievement]
        public let goalJustReached: Bool
        public let levelUp: Bool
    }

    /// Compte une dictée. Pur : la date et le calendrier sont donnés, rien n'est lu de l'horloge.
    /// Sans style (dictées reprises de l'historique, qui ne le garde pas), la dictée compte comme neutre.
    @discardableResult
    public mutating func record(words count: Int, appName: String?, style: AppStyle? = nil, at date: Date,
                                calendar: Calendar, goal: Int = DailyGoal.defaultTarget) -> Change {
        let day = DayKey(date, calendar: calendar)
        let wasReached = DailyGoal(wordsToday: wordsByDay[day] ?? 0, target: goal).isReached
        let levelBefore = Level(totalWords: words).number

        words += max(0, count)
        dictations += 1
        activeDays.insert(day)
        if let appName, !appName.isEmpty { apps.insert(appName) }
        wordsByDay[day, default: 0] += max(0, count)
        let oldestKept = Self.oldestKept(from: day, calendar: calendar)
        wordsByDay = wordsByDay.filter { $0.key >= oldestKept }
        dictationsByDay[day, default: 0] += 1
        dictationsByDay = dictationsByDay.filter { $0.key >= oldestKept }
        wordsByStyle[style ?? .neutral, default: 0] += max(0, count)
        dictationsByStyle[style ?? .neutral, default: 0] += 1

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
        let noon = day.noon(calendar: calendar)
        return DayKey(calendar.date(byAdding: .day, value: 1 - daysOfWordsKept, to: noon) ?? noon, calendar: calendar)
    }
}
