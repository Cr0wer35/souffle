import Foundation
import SouffleCore
import Testing

private func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func date(_ text: String, _ zone: String = "Europe/Paris") -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = TimeZone(identifier: zone)
    formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
    return formatter.date(from: text)!
}

@Suite("Streak and days")
struct StreakTests {
    let paris = calendar("Europe/Paris")

    @Test("A dictation at 23:59 and one at 00:01 are two days in a row")
    func midnight() {
        var progress = ProgressSnapshot()
        progress.record(words: 5, appName: "Notes", at: date("2026-12-10T23:59:00"), calendar: paris)
        progress.record(words: 5, appName: "Notes", at: date("2026-12-11T00:01:00"), calendar: paris)
        #expect(progress.streak(now: date("2026-12-11T09:00:00"), calendar: paris) == 2)
    }

    @Test("Yesterday's streak still counts until today ends, and the mascot waits")
    func waiting() {
        var progress = ProgressSnapshot()
        progress.record(words: 5, appName: nil, at: date("2026-12-09T10:00:00"), calendar: paris)
        progress.record(words: 5, appName: nil, at: date("2026-12-10T10:00:00"), calendar: paris)
        let now = date("2026-12-11T18:00:00")
        #expect(progress.streak(now: now, calendar: paris) == 2)
        #expect(Streak.isWaiting(progress.activeDays, now: now, calendar: paris))
        #expect(progress.streak(now: date("2026-12-12T08:00:00"), calendar: paris) == 0)
    }

    @Test("Across the spring daylight-saving change, days stay consecutive")
    func daylightSaving() {
        var progress = ProgressSnapshot()
        for day in ["2027-03-27", "2027-03-28", "2027-03-29"] {
            progress.record(words: 1, appName: nil, at: date("\(day)T12:00:00"), calendar: paris)
        }
        #expect(progress.streak(now: date("2027-03-29T20:00:00"), calendar: paris) == 3)
    }

    @Test("A day recorded in Paris keeps its date after moving to New York")
    func timeZoneChange() {
        var progress = ProgressSnapshot()
        progress.record(words: 1, appName: nil, at: date("2026-12-10T22:00:00"), calendar: paris)
        // 22:00 à Paris le 10 = 16:00 à New York le 10 ; le lendemain à New York, la série continue.
        let newYork = calendar("America/New_York")
        progress.record(words: 1, appName: nil, at: date("2026-12-11T10:00:00", "America/New_York"), calendar: newYork)
        #expect(progress.streak(now: date("2026-12-11T11:00:00", "America/New_York"), calendar: newYork) == 2)
    }

    @Test("The week runs from six days ago to today, active days marked")
    func week() {
        var progress = ProgressSnapshot()
        progress.record(words: 1, appName: nil, at: date("2026-12-05T12:00:00"), calendar: paris)
        progress.record(words: 1, appName: nil, at: date("2026-12-11T12:00:00"), calendar: paris)
        let week = Streak.week(progress.activeDays, now: date("2026-12-11T18:00:00"), calendar: paris)
        #expect(week.map(\.day.description) == ["2026-12-05", "2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11"])
        #expect(week.map(\.active) == [true, false, false, false, false, false, true])
    }

    @Test("The longest streak is the longest run of consecutive days, wherever it is")
    func longest() {
        func days(_ texts: [String]) -> Set<DayKey> {
            Set(texts.map { DayKey(date("\($0)T12:00:00"), calendar: paris) })
        }
        #expect(Streak.longest([], calendar: paris) == 0)
        #expect(Streak.longest(days(["2026-12-11"]), calendar: paris) == 1)
        #expect(Streak.longest(days(["2026-11-01", "2026-11-02", "2026-11-03", "2026-11-05", "2026-12-10", "2026-12-11"]),
                               calendar: paris) == 3)
        // Fin de mois, fin d'année et changement d'heure de printemps ne coupent pas la série.
        #expect(Streak.longest(days(["2026-12-30", "2026-12-31", "2027-01-01"]), calendar: paris) == 3)
        #expect(Streak.longest(days(["2027-03-27", "2027-03-28", "2027-03-29"]), calendar: paris) == 3)
    }

    @Test("Day keys survive a JSON round trip")
    func coding() throws {
        var progress = ProgressSnapshot()
        let change = progress.record(words: 12, appName: "Mail", at: date("2026-12-11T07:30:00"), calendar: paris)
        #expect(change.newAchievements == [.firstBreath, .earlyBird])
        let decoded = try JSONDecoder().decode(ProgressSnapshot.self, from: JSONEncoder().encode(progress))
        #expect(decoded == progress)
    }
}

@Suite("Goal, level and achievements")
struct GameTests {
    let paris = calendar("Europe/Paris")

    @Test("The goal is announced once, when it is crossed")
    func goalOnce() {
        var progress = ProgressSnapshot()
        let noon = date("2026-12-11T12:00:00")
        #expect(!progress.record(words: 200, appName: nil, at: noon, calendar: paris).goalJustReached)
        #expect(progress.record(words: 150, appName: nil, at: noon, calendar: paris).goalJustReached)
        #expect(!progress.record(words: 50, appName: nil, at: noon, calendar: paris).goalJustReached)
        #expect(progress.wordsToday(now: noon, calendar: paris) == 400)
        // Le lendemain, on repart de zéro.
        #expect(progress.wordsToday(now: date("2026-12-12T09:00:00"), calendar: paris) == 0)
    }

    @Test("Levels follow the thresholds; the last level is full")
    func levels() {
        #expect(Level(totalWords: 0).number == 1)
        #expect(Level(totalWords: 499).number == 1)
        #expect(Level(totalWords: 500).number == 2)
        #expect(Level(totalWords: 1_000).fraction == 0.5)
        #expect(Level(totalWords: 10_000_000).fraction == 1)
        #expect(Level(totalWords: -3).number == 1)
    }

    @Test("Each achievement unlocks once, at the dictation that earns it")
    func unlockOnce() {
        var progress = ProgressSnapshot()
        let noon = date("2026-12-11T12:00:00")
        #expect(progress.record(words: 9_990, appName: "Slack", at: noon, calendar: paris).newAchievements == [.firstBreath])
        #expect(progress.record(words: 10, appName: "Slack", at: noon, calendar: paris).newAchievements == [.chatterbox])
        #expect(progress.record(words: 10, appName: "Slack", at: noon, calendar: paris).newAchievements.isEmpty)
    }

    @Test("Ten different apps make a Tour de France; empty names do not count")
    func tourDeFrance() {
        var progress = ProgressSnapshot()
        let noon = date("2026-12-11T12:00:00")
        for index in 0..<9 { progress.record(words: 1, appName: "App \(index)", at: noon, calendar: paris) }
        #expect(progress.record(words: 1, appName: "", at: noon, calendar: paris).newAchievements.isEmpty)
        #expect(progress.record(words: 1, appName: "App 9", at: noon, calendar: paris).newAchievements == [.tourDeFrance])
    }

    @Test("Words are kept for 371 days; older days stay active days only")
    func pruning() {
        var progress = ProgressSnapshot()
        let start = date("2026-01-01T12:00:00")
        for offset in 0..<400 {
            progress.record(words: 1, appName: nil, at: paris.date(byAdding: .day, value: offset, to: start)!, calendar: paris)
        }
        #expect(progress.wordsByDay.count == 371)
        #expect(progress.wordsByDay.keys.min()?.description == "2026-01-30")
        #expect(progress.activeDays.count == 400)
    }
}

@Suite("Usage by kind of app")
struct StyleCountTests {
    let paris = calendar("Europe/Paris")

    @Test("Words and dictations are counted per style; no style counts as neutral")
    func countsPerStyle() {
        var progress = ProgressSnapshot()
        let noon = date("2026-12-11T12:00:00")
        progress.record(words: 10, appName: "Slack", style: .message, at: noon, calendar: paris)
        progress.record(words: 5, appName: "Slack", style: .message, at: noon, calendar: paris)
        progress.record(words: 7, appName: "Mail", style: .mail, at: noon, calendar: paris)
        progress.record(words: 3, appName: nil, at: noon, calendar: paris)
        #expect(progress.wordsByStyle == [.message: 15, .mail: 7, .neutral: 3])
        #expect(progress.dictationsByStyle == [.message: 2, .mail: 1, .neutral: 1])
    }

    @Test("Style counts survive a JSON round trip")
    func roundTrip() throws {
        var progress = ProgressSnapshot()
        progress.record(words: 4, appName: "Terminal", style: .technical, at: date("2026-12-11T12:00:00"), calendar: paris)
        let decoded = try JSONDecoder().decode(ProgressSnapshot.self, from: JSONEncoder().encode(progress))
        #expect(decoded == progress)
    }

    @Test("A progress file written before the styles still reads, with empty style counts")
    func decodesTodaysFile() throws {
        // Écrit tel quel par la version d'avant les styles (JSONEncoder, clés triées pour la lecture).
        let saved = #"{"activeDays":["2026-12-11","2026-12-10"],"apps":["Mail","Slack"],"dictations":2,"unlocked":["early-bird",818577000,"first-breath",818577000],"words":42,"wordsByDay":["2026-12-10",12,"2026-12-11",30]}"#
        let progress = try JSONDecoder().decode(ProgressSnapshot.self, from: Data(saved.utf8))
        #expect(progress.words == 42)
        #expect(progress.dictations == 2)
        #expect(progress.activeDays.map(\.description).sorted() == ["2026-12-10", "2026-12-11"])
        #expect(progress.apps == ["Mail", "Slack"])
        #expect(progress.wordsToday(now: date("2026-12-11T18:00:00"), calendar: paris) == 30)
        #expect(progress.unlocked[.earlyBird] == Date(timeIntervalSinceReferenceDate: 818_577_000))
        #expect(Set(progress.unlocked.keys) == [.earlyBird, .firstBreath])
        #expect(progress.wordsByStyle.isEmpty)
        #expect(progress.dictationsByStyle.isEmpty)
        #expect(progress.dictationsByDay.isEmpty)
    }

    @Test("Dictations are counted per day, and the calendar shows them; unknown days stay unknown")
    func dictationsPerDay() {
        var progress = ProgressSnapshot()
        progress.record(words: 5, appName: nil, at: date("2026-12-10T09:00:00"), calendar: paris)
        progress.record(words: 7, appName: nil, at: date("2026-12-11T09:00:00"), calendar: paris)
        progress.record(words: 3, appName: nil, at: date("2026-12-11T23:59:00"), calendar: paris)
        #expect(progress.dictationsByDay.mapKeys(\.description) == ["2026-12-10": 1, "2026-12-11": 2])
        let grid = ActivityCalendar(words: progress.wordsByDay, dictations: progress.dictationsByDay, weeks: 1,
                                    now: date("2026-12-11T18:00:00"), calendar: paris)
        #expect(grid.weeks.flatMap { $0 }.map(\.dictations) == [nil, nil, nil, 1, 2])
    }
}

private extension Dictionary {
    func mapKeys<T: Hashable>(_ transform: (Key) -> T) -> [T: Value] {
        Dictionary<T, Value>(uniqueKeysWithValues: map { (transform($0.key), $0.value) })
    }
}

@Suite("Activity calendar")
struct ActivityCalendarTests {
    let paris = calendar("Europe/Paris")

    private func key(_ text: String) -> DayKey { DayKey(date("\(text)T12:00:00"), calendar: paris) }

    @Test("Weeks start on Monday and the last one stops at today, even with a Sunday-first calendar")
    func mondayStart() {
        // Vendredi 11 décembre 2026 ; le calendrier grégorien par défaut commence le dimanche.
        let grid = ActivityCalendar(words: [:], weeks: 3, now: date("2026-12-11T18:00:00"), calendar: paris)
        #expect(grid.weeks.count == 3)
        #expect(grid.weeks.map { $0.first?.day.description } == ["2026-11-23", "2026-11-30", "2026-12-07"])
        #expect(grid.weeks.map(\.count) == [7, 7, 5])
        #expect(grid.weeks.last?.last?.day.description == "2026-12-11")
    }

    @Test("On a Monday the last week holds today alone; on a Sunday it is full")
    func weekEdges() {
        let monday = ActivityCalendar(words: [:], weeks: 2, now: date("2026-12-14T08:00:00"), calendar: paris)
        #expect(monday.weeks.last?.map(\.day.description) == ["2026-12-14"])
        let sunday = ActivityCalendar(words: [:], weeks: 2, now: date("2026-12-13T23:00:00"), calendar: paris)
        #expect(sunday.weeks.map(\.count) == [7, 7])
        #expect(sunday.weeks.last?.last?.day.description == "2026-12-13")
    }

    @Test("Levels follow the quartiles of the active days in the grid; no words is level 0")
    func levels() {
        let words = [key("2026-12-07"): 10, key("2026-12-08"): 20, key("2026-12-09"): 30, key("2026-12-10"): 40,
                     // Hors de la grille : ne compte pas dans les quartiles.
                     key("2026-01-05"): 10_000]
        let grid = ActivityCalendar(words: words, weeks: 1, now: date("2026-12-11T18:00:00"), calendar: paris)
        #expect(grid.weeks.flatMap { $0 }.map(\.level) == [1, 2, 3, 4, 0])
        #expect(grid.weeks.flatMap { $0 }.map(\.words) == [10, 20, 30, 40, 0])
    }

    @Test("A single active day, or equal days, are at the top level")
    func singleDay() {
        let grid = ActivityCalendar(words: [key("2026-12-08"): 3, key("2026-12-09"): 3], weeks: 1,
                                    now: date("2026-12-11T18:00:00"), calendar: paris)
        #expect(grid.weeks.flatMap { $0 }.map(\.level) == [0, 4, 4, 0, 0])
    }

    @Test("Across both daylight-saving changes, every day appears once, in order")
    func daylightSaving() {
        // Du lundi 19 octobre 2026 au mercredi 31 mars 2027 : passages à l'heure d'hiver et d'été.
        let grid = ActivityCalendar(words: [:], weeks: 24, now: date("2027-03-31T00:30:00"), calendar: paris)
        let days = grid.weeks.flatMap { $0 }.map(\.day)
        #expect(days.first?.description == "2026-10-19")
        #expect(days.last?.description == "2027-03-31")
        #expect(zip(days, days.dropFirst()).allSatisfy { $1.previous(calendar: paris) == $0 })
    }
}

@Suite("Usage by style")
struct UsageByStyleTests {
    @Test("Nothing counted gives no share")
    func empty() {
        #expect(UsageByStyle(counts: [:]).shares.isEmpty)
        #expect(UsageByStyle(counts: [.mail: 0]).shares.isEmpty)
    }

    @Test("Shares are sorted by use, ties by name, and zero counts are left out")
    func sorted() {
        let usage = UsageByStyle(counts: [.technical: 2, .message: 1, .mail: 1, .document: 0])
        #expect(usage.shares.map(\.style) == [.technical, .mail, .message])
        #expect(usage.shares.map(\.count) == [2, 1, 1])
        #expect(usage.shares.map(\.percent) == [50, 25, 25])
    }

    @Test("Rounded percentages add up to exactly 100")
    func roundsTo100() {
        #expect(UsageByStyle(counts: [.document: 1, .mail: 1, .message: 1]).shares.map(\.percent) == [34, 33, 33])
        #expect(UsageByStyle(counts: [.technical: 2, .message: 1]).shares.map(\.percent) == [67, 33])
        #expect(UsageByStyle(counts: [.neutral: 7]).shares.map(\.percent) == [100])
        let uneven: [AppStyle: Int] = [.technical: 997, .message: 1, .mail: 1, .document: 1, .neutral: 3]
        #expect(UsageByStyle(counts: uneven).shares.map(\.percent).reduce(0, +) == 100)
    }
}
