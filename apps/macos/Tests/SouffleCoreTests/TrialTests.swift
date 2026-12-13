import Foundation
import SouffleCore
import Testing

@Suite("Trial")
struct TrialTests {
    private let end = Date(timeIntervalSince1970: 1_800_000_000)

    private func trial(_ plan: String = "trial", before seconds: TimeInterval) -> Trial {
        Trial(Account(email: "claire@exemple.fr", trialEndsAt: end, plan: plan), now: end.addingTimeInterval(-seconds))
    }

    /// La même règle que `trial_days_left` du serveur.
    @Test("A day that has started counts as a day left")
    func daysLeft() {
        let day: TimeInterval = 86_400
        #expect(trial(before: 15 * day) == .running(daysLeft: 15))
        #expect(trial(before: 14 * day + 3_600) == .running(daysLeft: 15))
        #expect(trial(before: day + 1) == .running(daysLeft: 2))
        #expect(trial(before: day) == .running(daysLeft: 1))
        #expect(trial(before: 1) == .running(daysLeft: 1))
    }

    @Test("It is over at its end, not a day later, and as soon as the server says so")
    func over() {
        #expect(trial(before: 0) == .over)
        #expect(trial(before: -1) == .over)
        #expect(trial("expired", before: 86_400) == .over)
    }

    @Test("Other plans have no trial, including one this version does not know", arguments: ["paid", "friend", "team"])
    func otherPlans(plan: String) {
        #expect(trial(plan, before: -86_400) == .notInTrial)
        #expect(Trial.notInTrial.title == nil)
    }

    @Test("What is written, in good French")
    func titles() {
        #expect(Trial.running(daysLeft: 12).title == "Il vous reste 12\u{00A0}jours d’essai")
        #expect(Trial.running(daysLeft: 1).title == "Il vous reste 1\u{00A0}jour d’essai")
        #expect(Trial.over.title == "Essai terminé")
    }
}
