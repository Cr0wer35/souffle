import Foundation
import SouffleCore
import Testing

@Suite("Progress: the total and this Mac's batch, merged")
struct ProgressMergeTests {
    private let paris = Fixture.paris

    /// Un compte dont le total vient d'arriver.
    private func ledger(_ total: ProgressTotal) -> ProgressLedger {
        var ledger = ProgressLedger()
        ledger.received(total)
        return ledger
    }

    @discardableResult
    private func dictate(_ ledger: inout ProgressLedger, _ words: Int = 5, app: String? = "Notes",
                         at text: String = "2026-12-11T12:00:00") -> ProgressLedger.Change {
        ledger.record(words: words, app: app, style: .neutral, at: Fixture.at(text), calendar: paris)
    }

    @Test("The streak runs over the days of the total, its older runs, and this Mac's")
    func streakAcrossMacs() {
        var progress = ledger(Fixture.total(days: ["2026-12-09": Fixture.counts(10, 1), "2026-12-10": Fixture.counts(0, 0)],
                                            olderDays: [ProgressTotal.Run(first: "2025-01-01", length: 4)]))
        dictate(&progress)
        let view = progress.view
        #expect(view.streak(now: Fixture.at("2026-12-11T18:00:00"), calendar: paris) == 3)
        #expect(view.longestStreak(calendar: paris) == 4, "the older run of four days")
        #expect(view.activeDays.count == 7)
    }

    @Test("Older runs of days cross months, years and leap days")
    func olderRuns() {
        let progress = ledger(Fixture.total(olderDays: [ProgressTotal.Run(first: "2024-02-28", length: 3),
                                                        ProgressTotal.Run(first: "2024-12-31", length: 2)]))
        #expect(progress.view.activeDays.map(\.description).sorted()
                == ["2024-02-28", "2024-02-29", "2024-03-01", "2024-12-31", "2025-01-01"])
    }

    @Test("The level and the goal count the words of every Mac")
    func levelAndGoalOnTheTotal() {
        var progress = ledger(Fixture.total(words: 400, dictations: 4, days: ["2026-12-11": Fixture.counts(200, 2)]))
        let change = dictate(&progress, 150)
        #expect(change.levelUp, "400 + 150 crosses 500")
        #expect(change.goalJustReached, "200 + 150 crosses 300")
        let view = progress.view
        #expect(view.words == 550)
        #expect(view.dictations == 5)
        #expect(view.wordsToday(now: Fixture.at("2026-12-11T18:00:00"), calendar: paris) == 350)
        #expect(!dictate(&progress, 50).goalJustReached, "announced once")
    }

    @Test("A badge already in the total is never earned again here")
    func badgeOfTheTotal() {
        var progress = ledger(Fixture.total(words: 3, dictations: 1, badges: ["first-breath": Fixture.at("2026-12-01T10:00:00")]))
        #expect(dictate(&progress).newAchievements.isEmpty)
        #expect(progress.view.unlocked[.firstBreath] == Fixture.at("2026-12-01T10:00:00"))
    }

    @Test("A badge reached thanks to another Mac is earned at the next dictation here, once")
    func badgeReachedOnTheTotal() {
        var progress = ledger(Fixture.total(words: 9_995, dictations: 50, badges: ["first-breath": Fixture.at("2026-12-01T10:00:00")]))
        #expect(dictate(&progress, 10).newAchievements == [.chatterbox])
        #expect(dictate(&progress, 10).newAchievements.isEmpty)
    }

    @Test("A badge earned here is not earned again when the total brings it back")
    func badgeBackFromTheServer() {
        var progress = ledger(Fixture.total())
        #expect(dictate(&progress).newAchievements == [.firstBreath])
        let earned = Fixture.at("2026-12-11T12:00:00")
        _ = progress.sendAll(answering: Fixture.total(words: 5, dictations: 1, apps: 1, badges: ["first-breath": earned]))
        #expect(dictate(&progress).newAchievements.isEmpty)
        #expect(progress.view.unlocked == [.firstBreath: earned])
    }

    @Test("« Tour du Mac » with an account: on the total's count only, an app already sent by another Mac never twice")
    func tourOfApps() {
        let first = ["first-breath": Fixture.at("2026-12-01T10:00:00")]
        var progress = ledger(Fixture.total(words: 9, dictations: 9, apps: 9, badges: first))
        #expect(dictate(&progress, app: "Mail").newAchievements.isEmpty, "Mail may be one of the nine, sent by another Mac")
        #expect(progress.view.appCount == 9)
        #expect(dictate(&progress, app: "Slack").newAchievements.isEmpty, "not counted before the server says so")
        _ = progress.sendAll(answering: Fixture.total(words: 19, dictations: 11, apps: 9, badges: first))
        #expect(dictate(&progress, app: "Slack").newAchievements.isEmpty, "Mail was one of the nine: still nine")
        _ = progress.sendAll(answering: Fixture.total(words: 24, dictations: 12, apps: 10, badges: first))
        #expect(dictate(&progress, app: "Notes").newAchievements == [.tourOfApps], "at the next dictation after the sync")
    }

    @Test("« Tour du Mac » never signed in: the apps of this Mac")
    func tourOfAppsWithoutAnAccount() {
        var progress = ProgressLedger()
        for app in (1...9).map({ "App \($0)" }) { dictate(&progress, app: app) }
        #expect(dictate(&progress, app: "").newAchievements.isEmpty, "an empty name is no app")
        #expect(dictate(&progress, app: "App 1").newAchievements.isEmpty)
        #expect(dictate(&progress, app: "App 10").newAchievements == [.tourOfApps])
        #expect(progress.view.appCount == 10)
    }

    @Test("Days are Gregorian in the Mac's time zone, whatever calendar the Region settings choose")
    func buddhistCalendar() throws {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = paris.timeZone
        let night = Fixture.at("2026-12-11T23:30:00")
        #expect(DayKey(night, calendar: buddhist).description == "2026-12-11")
        #expect(DayKey(night, calendar: buddhist).previous(calendar: buddhist).description == "2026-12-10")
        var progress = ledger(Fixture.total(days: ["2026-12-10": Fixture.counts(10, 1)]))
        progress.record(words: 5, app: nil, style: .neutral, at: night, calendar: buddhist)
        #expect(progress.view.streak(now: night, calendar: buddhist) == 2)
        #expect(progress.view.wordsToday(now: night, calendar: buddhist) == 5)
        #expect(try progress.requireBody().days.keys.sorted() == ["2026-12-11"])
    }

    @Test("A day active with unknown counts shows as active in the calendar, its dictations unknown")
    func unknownDayInTheCalendar() {
        var progress = ledger(Fixture.total(days: ["2026-12-10": Fixture.counts(0, 0)]))
        dictate(&progress, 40)
        let cells = progress.view.activity(weeks: 1, now: Fixture.at("2026-12-11T18:00:00"), calendar: paris)
            .weeks.flatMap { $0 }
        #expect(cells.map { $0.level > 0 } == [false, false, false, true, true])
        #expect(cells.map(\.dictations) == [nil, nil, nil, nil, 1])
    }

    @Test("Usage by kind of app adds the total's styles and this Mac's; unknown styles are left out")
    func usage() {
        var progress = ledger(ProgressTotal(account: Fixture.accountA, epoch: 0, salt: Fixture.salt,
                                            styles: ["mail": Fixture.counts(10, 3), "a-style-of-2027": Fixture.counts(5, 1)]))
        progress.record(words: 5, app: nil, style: .mail, at: Fixture.at("2026-12-11T12:00:00"), calendar: paris)
        #expect(progress.view.usage.shares.map(\.count) == [4])
    }
}
