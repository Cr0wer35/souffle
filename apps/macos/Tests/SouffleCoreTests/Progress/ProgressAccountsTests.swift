import Foundation
import SouffleCore
import Testing

@Suite("Progress: sending, and changing accounts")
struct ProgressAccountsTests {
    private let paris = Fixture.paris

    private func dictate(_ ledger: inout ProgressLedger, _ words: Int = 5, app: String? = "Notes") {
        ledger.record(words: words, app: app, style: .neutral, at: Fixture.at("2026-12-11T12:00:00"), calendar: paris)
    }

    private func words(_ ledger: ProgressLedger) -> Int { ledger.view.words }

    @Test("A batch whose answer was lost goes again with the same id; a dictation during the send waits for the next")
    func inFlight() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total())
        dictate(&ledger, 5)
        let first = try ledger.requireBody()
        dictate(&ledger, 7)
        let again = try ledger.requireBody()
        #expect(again == first, "no answer: the same batch, the same id")
        ledger.sent(first.id, total: Fixture.total(words: 5, dictations: 1, apps: 1))
        #expect(words(ledger) == 12, "the total and the dictation made during the send")
        let second = try ledger.requireBody()
        #expect(second.id != first.id)
        #expect(second.words == 7)
        #expect(second.apps.isEmpty, "Notes is already counted for this account")
    }

    @Test("A batch the server refuses as malformed is dropped, never sent again")
    func rejected() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total())
        dictate(&ledger)
        let body = try ledger.requireBody()
        ledger.rejected(body.id)
        #expect(ledger.nextStep(now: Fixture.now) == .done)
    }

    @Test("Another account signed in: the first one's batch is kept aside, the screens show the new account's total")
    func anotherAccount() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA, epoch: 2, words: 100, dictations: 10))
        dictate(&ledger, 5)
        ledger.sessionOpened()
        #expect(ledger.nextStep(now: Fixture.now) == .read, "whose account it is comes from the total")
        ledger.received(Fixture.total(Fixture.accountB, words: 40, dictations: 4))
        #expect(ledger.owner == .account(Fixture.accountB))
        #expect(words(ledger) == 40)
        #expect(ledger.nextStep(now: Fixture.now) == .done, "A's batch is not B's")
        dictate(&ledger, 3)

        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountA, epoch: 2, words: 100, dictations: 10))
        #expect(words(ledger) == 105, "A's total and its batch kept aside")
        let body = try ledger.requireBody()
        #expect(body.words == 5)
        #expect(body.epoch == 2)
    }

    @Test("Dictations made after a sign-in, before the account is known, go to that account")
    func dictationBeforeTheAccountIsKnown() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA))
        dictate(&ledger, 5)
        ledger.sessionOpened()
        dictate(&ledger, 7)
        ledger.received(Fixture.total(Fixture.accountB))
        #expect(words(ledger) == 7)
        #expect(try ledger.requireBody().words == 7)

        var same = ProgressLedger()
        same.received(Fixture.total(Fixture.accountA))
        dictate(&same, 5)
        same.sessionOpened()
        dictate(&same, 7)
        same.received(Fixture.total(Fixture.accountA))
        #expect(same.sendAll(answering: Fixture.total(Fixture.accountA)).map(\.words).reduce(0, +) == 12)
    }

    @Test("Dictations of a session closed before its account was known never go to the next session's account")
    func newcomerOfAClosedSession() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA))
        ledger.sessionOpened()
        dictate(&ledger, 7)
        ledger.sessionOpened()
        dictate(&ledger, 2)
        ledger.received(Fixture.total(Fixture.accountB))
        #expect(words(ledger) == 2)
        #expect(ledger.sendAll(answering: Fixture.total(Fixture.accountB)).map(\.words) == [2])
    }

    @Test("Signed out before the account was known: that session's dictations stay with this Mac's progress")
    func newcomersAtSignOut() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA))
        dictate(&ledger, 5)
        _ = ledger.sendAll(answering: Fixture.total(Fixture.accountA, words: 5, dictations: 1, apps: 1))
        ledger.sessionOpened()
        dictate(&ledger, 7)
        ledger.sessionClosed()
        dictate(&ledger, 2)
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountA, words: 5, dictations: 1, apps: 1))
        let bodies = ledger.sendAll(answering: Fixture.total(Fixture.accountA))
        #expect(bodies.map(\.words) == [7, 2], "nothing lost at the next sign-in, the session's batch under its own id")
        #expect(bodies.flatMap(\.apps) == [], "Notes is already counted for this account")
    }

    @Test("The account deleted: its progress leaves this Mac too, its batches, its total and its waiting erase")
    func accountDeleted() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA, epoch: 2, words: 100, dictations: 10))
        dictate(&ledger, 5)
        ledger.eraseEverywhere(sessionOpen: true)
        dictate(&ledger, 3)
        let wiped = ledger.accountDeleted()
        #expect(wiped)
        ledger.sessionClosed()
        #expect(ledger.owner == .nobody)
        #expect(!ledger.belongsToAnAccount)
        #expect(ledger.state == .neverSent)
        #expect(words(ledger) == 0)
        dictate(&ledger, 4)
        ledger.received(Fixture.total(Fixture.accountB))
        #expect(ledger.sendAll(answering: Fixture.total(Fixture.accountB)).map(\.words) == [4],
                "only what was dictated since, for the next account")
    }

    @Test("An account deleted before its total named it: this Mac's batches and its waiting erase stay for their account")
    func deletedBeforeItsTotal() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA, epoch: 2, words: 100, dictations: 10))
        dictate(&ledger, 5)
        ledger.eraseEverywhere(sessionOpen: false)
        dictate(&ledger, 3)
        ledger.sessionOpened()
        dictate(&ledger, 7)
        let wiped = ledger.accountDeleted()
        #expect(!wiped, "not this Mac's account as far as it knows")
        ledger.sessionClosed()
        #expect(ledger.owner == .account(Fixture.accountA))
        #expect(ledger.state == .erasePending, "A's erase still waits")
        #expect(words(ledger) == 3, "the deleted session's dictation is gone, A's stays")
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountA, epoch: 2, words: 100, dictations: 10))
        ledger.answerErase(epoch: 3)
        #expect(ledger.sendAll(answering: Fixture.total(Fixture.accountA, epoch: 3)).map(\.words) == [3])
    }

    @Test("An account deleted before its total named it: progress never sent stays for the first account")
    func neverSentAfterADeletionBeforeItsTotal() throws {
        var ledger = ProgressLedger()
        dictate(&ledger, 5)
        ledger.sessionOpened()
        let wiped = ledger.accountDeleted()
        #expect(!wiped)
        ledger.sessionClosed()
        #expect(ledger.state == .neverSent)
        #expect(words(ledger) == 5)
    }

    @Test("Kept aside for an account, then another account deleted: signing in to the first sends both, nothing lost")
    func asideAfterADeletion() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA))
        dictate(&ledger, 6)
        ledger.received(Fixture.total(Fixture.accountB))
        ledger.accountDeleted()
        ledger.sessionClosed()
        dictate(&ledger, 4)
        ledger.received(Fixture.total(Fixture.accountA))
        #expect(ledger.sendAll(answering: Fixture.total(Fixture.accountA)).map(\.words).reduce(0, +) == 10)
    }

    @Test("Progress never sent goes to the first account, whatever the sign-ins before")
    func neverSentGoesToTheFirst() throws {
        var ledger = ProgressLedger()
        dictate(&ledger, 5)
        ledger.sessionOpened()
        dictate(&ledger, 7)
        ledger.received(Fixture.total(Fixture.accountB))
        #expect(try ledger.requireBody().words == 12)
    }

    @Test("Sent at most once an hour, and only when something changed")
    func hourly() {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total())
        let now = Fixture.at("2026-12-11T12:00:00")
        #expect(!ledger.sendDue(lastAttempt: nil, now: now), "nothing to send")
        dictate(&ledger)
        #expect(ledger.state == .waitingForTheNetwork)
        #expect(ledger.sendDue(lastAttempt: nil, now: now))
        #expect(!ledger.sendDue(lastAttempt: now.addingTimeInterval(-59 * 60), now: now))
        #expect(ledger.sendDue(lastAttempt: now.addingTimeInterval(-60 * 60), now: now))
    }
}
