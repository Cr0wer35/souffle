import Foundation
import SouffleCore
import Testing

@Suite("Account plan")
struct AccountPlanTests {
    private let end = Date(timeIntervalSince1970: 1_800_000_000)

    private func plan(_ name: String = "trial", week: FreeWeek? = nil, before seconds: TimeInterval) -> AccountPlan {
        AccountPlan(Account(email: "claire@exemple.fr", trialEndsAt: end, plan: name, freeWeek: week), now: end.addingTimeInterval(-seconds))
    }

    @Test("A day of the trial that has started counts as a day left")
    func daysLeft() {
        let day: TimeInterval = 86_400
        #expect(plan(before: 15 * day) == .trial(daysLeft: 15))
        #expect(plan(before: 14 * day + 3_600) == .trial(daysLeft: 15))
        #expect(plan(before: day + 1) == .trial(daysLeft: 2))
        #expect(plan(before: day) == .trial(daysLeft: 1))
        #expect(plan(before: 1) == .trial(daysLeft: 1))
    }

    @Test("Once the trial is over the free part begins, even if the account was read before")
    func free() {
        #expect(plan(before: 0) == .free(.untouched))
        #expect(plan("free", before: 86_400) == .free(.untouched))
        let week = FreeWeek(wordsLeft: 380, meetingSecondsLeft: 600, resetsAt: end.addingTimeInterval(60))
        #expect(plan("free", week: week, before: 0) == .free(week))
    }

    @Test("A week that ended while the app was open is whole again")
    func weekOver() {
        let week = FreeWeek(wordsLeft: 0, meetingSecondsLeft: 0, resetsAt: end)
        #expect(plan("free", week: week, before: 1) == .free(week))
        #expect(plan("free", week: week, before: 0) == .free(.untouched))
    }

    @Test("Other plans say nothing, including one this version does not know", arguments: ["friend", "team"])
    func otherPlans(name: String) {
        #expect(plan(name, before: -86_400) == .other)
        #expect(AccountPlan.other.trialTitle == nil)
        #expect(AccountPlan.subscriber.trialTitle == nil)
    }

    @Test("What is written of the trial, in good French")
    func titles() {
        #expect(AccountPlan.trial(daysLeft: 12).trialTitle == "Il vous reste 12\u{00A0}jours d’essai")
        #expect(AccountPlan.trial(daysLeft: 1).trialTitle == "Il vous reste 1\u{00A0}jour d’essai")
        #expect(AccountPlan.free(.untouched).trialTitle == nil)
    }

    @Test("Who pays is known by name, even past the end of the trial")
    func paid() {
        #expect(plan("subscriber", before: -86_400) == .subscriber)
        #expect(plan("lifetime", before: -86_400) == .lifetime)
    }

    @Test("A payment is confirmed by the plan it gives, not by another one")
    func confirmed() {
        #expect(AccountPlan.subscriber.includes(.year) && AccountPlan.subscriber.includes(.month))
        #expect(!AccountPlan.subscriber.includes(.lifetime), "a subscriber who has just taken the lifetime offer still waits")
        #expect(AccountPlan.lifetime.includes(.lifetime))
        #expect(!AccountPlan.free(.untouched).includes(.month) && !AccountPlan.trial(daysLeft: 3).includes(.year))
    }
}

@Suite("Free week")
struct FreeWeekTests {
    private let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()
    /// Lundi 14 décembre 2026, 10 h à Paris.
    private let monday = Date(timeIntervalSince1970: 1_797_238_800)

    private func week(_ words: Int, hours: Double?) -> FreeWeek {
        FreeWeek(wordsLeft: words, meetingSecondsLeft: 750, resetsAt: hours.map { monday.addingTimeInterval($0 * 3_600) })
    }

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    @Test("It is said the way people name days")
    func end() {
        let name = { (hours: Double) in week(0, hours: hours).end(now: monday, calendar: paris).map { plain($0.name) } }
        #expect(name(4.5) == "14 h 30")
        #expect(name(14) == "demain")
        #expect(name(72) == "jeudi")
        #expect(name(6 * 24) == "dimanche")
        #expect(name(7 * 24) == "lundi prochain")
        #expect(week(0, hours: 4.5).end(now: monday, calendar: paris).map { plain($0.restart) } == "Elle repart à 14 h 30.")
        #expect(FreeWeek.untouched.end(now: monday, calendar: paris) == nil)
    }

    @Test("Used words first, then what is left once four fifths are gone, then the day it starts again")
    func caption() {
        let caption = { (words: Int) in plain(week(words, hours: 72).caption(now: monday, calendar: paris)) }
        #expect(caption(380) == "620 mots sur 1 000 cette semaine")
        #expect(caption(210) == "790 mots sur 1 000 cette semaine")
        #expect(caption(200) == "Plus que 200 mots jusqu’à jeudi")
        #expect(caption(0) == "Semaine utilisée. Elle repart jeudi.")
        #expect(plain(FreeWeek.untouched.caption(now: monday, calendar: paris)) == "0 mots sur 1 000 cette semaine")
    }

    @Test("The account page counts the meetings too")
    func detail() {
        #expect(plain(week(380, hours: 72).detail(now: monday, calendar: paris))
            == "Formule gratuite : 1 000 mots et 30 min de réunion par semaine. Il vous reste 380 mots et 12 min jusqu’à jeudi.")
        #expect(plain(FreeWeek.untouched.detail(now: monday, calendar: paris))
            == "Formule gratuite : 1 000 mots et 30 min de réunion par semaine.")
    }
}
