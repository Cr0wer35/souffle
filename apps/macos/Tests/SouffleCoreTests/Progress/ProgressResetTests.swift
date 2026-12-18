import Foundation
import SouffleCore
import Testing

@Suite("Progress: reset, copied Macs, refused batches")
struct ProgressResetTests {
    private let paris = Fixture.paris

    private func dictate(_ ledger: inout ProgressLedger, _ words: Int = 5, app: String? = "Notes") {
        ledger.record(words: words, app: app, style: .neutral, at: Fixture.at("2026-12-11T12:00:00"), calendar: paris)
    }

    private func words(_ ledger: ProgressLedger) -> Int { ledger.view.words }

    /// Un compte au numéro 2 avec 100 mots, et 5 mots de ce Mac pas encore envoyés.
    private func signedIn() -> ProgressLedger {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        dictate(&ledger)
        return ledger
    }

    // MARK: - Remettre à zéro

    @Test("Signed in: everything empties at once, and the server is erased by the reset's id before any batch")
    func eraseEverywhere() throws {
        var ledger = signedIn()
        ledger.eraseEverywhere(sessionOpen: true)
        #expect(words(ledger) == 0)
        #expect(ledger.view.unlocked.isEmpty)
        #expect(ledger.state == .erasePending)
        dictate(&ledger, 3)
        let erase = ledger.nextStep(now: Fixture.now)
        guard case .erase = erase else { Issue.record("an erase first, got \(erase)"); return }
        #expect(ledger.nextStep(now: Fixture.now) == erase, "no answer, no network: the same id, still first")
        ledger.answerErase(epoch: 3)
        let body = try ledger.requireBody()
        #expect(body.epoch == 3, "made after the reset, it counts in the new epoch")
        #expect(body.words == 3)
        ledger.sent(body.id, total: Fixture.total(epoch: 3, words: 3, dictations: 1))
        #expect(ledger.nextStep(now: Fixture.now) == .done)
        #expect(words(ledger) == 3)
    }

    @Test("Two resets draw two ids: the server erases twice")
    func twoResets() {
        var ledger = signedIn()
        ledger.eraseEverywhere(sessionOpen: true)
        let first = ledger.nextStep(now: Fixture.now)
        ledger.eraseEverywhere(sessionOpen: true)
        #expect(ledger.nextStep(now: Fixture.now) != first)
    }

    @Test("The answer to the first of two resets leaves the second one waiting")
    func answerOfAnotherReset() throws {
        var ledger = signedIn()
        ledger.eraseEverywhere(sessionOpen: true)
        guard case .erase(let first) = ledger.nextStep(now: Fixture.now) else { Issue.record("an erase"); return }
        ledger.eraseEverywhere(sessionOpen: true)
        let second = ledger.nextStep(now: Fixture.now)
        ledger.erased(id: first, epoch: 3)
        #expect(ledger.state == .erasePending)
        #expect(ledger.nextStep(now: Fixture.now) == second, "the second reset still goes")
        ledger.answerErase(epoch: 4)
        #expect(ledger.state != .erasePending)
        dictate(&ledger, 2)
        #expect(try ledger.requireBody().epoch == 4)
    }

    @Test("Signed out, progress already with an account: emptied here, erased on the server at the next sign-in, first")
    func eraseWhileSignedOut() throws {
        var ledger = signedIn()
        #expect(ledger.belongsToAnAccount)
        ledger.eraseEverywhere(sessionOpen: false)
        #expect(words(ledger) == 0)
        #expect(ledger.state == .erasePending)
        let erase = ledger.nextStep(now: Fixture.now)
        ledger.sessionOpened()
        dictate(&ledger, 3)
        #expect(ledger.nextStep(now: Fixture.now) == .read)
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        #expect(words(ledger) == 3, "the total waiting to be erased is not shown again")
        #expect(ledger.nextStep(now: Fixture.now) == erase)
        ledger.answerErase(epoch: 3)
        #expect(try ledger.requireBody().epoch == 3)
    }

    @Test("Never sent and signed out: emptied here, nothing to erase on a server")
    func eraseNeverSent() {
        var ledger = ProgressLedger()
        dictate(&ledger)
        #expect(!ledger.belongsToAnAccount)
        ledger.eraseEverywhere(sessionOpen: false)
        #expect(words(ledger) == 0)
        #expect(ledger.state == .neverSent)
    }

    @Test("Signed in before the total names the account: no reset, asked or not; possible again once it is named")
    func noResetBeforeTheAccountIsKnown() {
        var never = ProgressLedger()
        dictate(&never, 5)
        #expect(never.canErase(sessionOpen: false))
        never.sessionOpened()
        #expect(!never.canErase(sessionOpen: true), "it will go to the account the total names: which one is not known")
        let before = never
        never.eraseEverywhere(sessionOpen: true)
        #expect(never == before, "asked from a confirmation left open: nothing is erased, nothing waits")
        never.received(Fixture.total())
        #expect(never.canErase(sessionOpen: true))

        var known = signedIn()
        #expect(known.canErase(sessionOpen: true))
        known.sessionOpened()
        #expect(!known.canErase(sessionOpen: true), "another session: its account may be another one")
        let kept = known
        known.eraseEverywhere(sessionOpen: true)
        #expect(known == kept)
        known.sessionClosed()
        #expect(known.canErase(sessionOpen: false), "signed out: the account of this Mac's progress is the one erased")
        #expect(words(known) == 105)
    }

    @Test("An erase owed to an account outlives a session closed before its total: the same erase, first, when the account is back")
    func eraseOwedOutlivesASessionNeverNamed() {
        var ledger = signedIn()
        ledger.sessionClosed()
        ledger.eraseEverywhere(sessionOpen: false)
        let erase = ledger.nextStep(now: Fixture.now)
        guard case .erase = erase else { Issue.record("an erase waits, got \(erase)"); return }
        ledger.sessionOpened()
        ledger.eraseEverywhere(sessionOpen: true)
        ledger.sessionClosed()
        #expect(ledger.state == .erasePending)
        ledger.sessionOpened()
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        #expect(ledger.nextStep(now: Fixture.now) == erase)
    }

    @Test("An erase waiting for an account goes aside with it, and first when that account is back")
    func eraseKeptAside() throws {
        var ledger = signedIn()
        ledger.eraseEverywhere(sessionOpen: true)
        let erase = ledger.nextStep(now: Fixture.now)
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountB, epoch: 4, words: 40, dictations: 4))
        #expect(ledger.state != .erasePending, "B is not the account that was reset")
        dictate(&ledger, 2)
        #expect(try ledger.requireBody().words == 2)
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountA, epoch: 2, words: 100, dictations: 10))
        #expect(ledger.state == .erasePending)
        #expect(ledger.nextStep(now: Fixture.now) == erase)
    }

    @Test("A reset made elsewhere while an erase waits here: this Mac's erase still goes, by its id")
    func resetElsewhereFirst() throws {
        var ledger = signedIn()
        ledger.eraseEverywhere(sessionOpen: true)
        let erase = ledger.nextStep(now: Fixture.now)
        dictate(&ledger, 4)
        ledger.received(Fixture.total(epoch: 3, words: 8, dictations: 1))
        #expect(ledger.state == .erasePending)
        #expect(ledger.nextStep(now: Fixture.now) == erase, "the server erases what the other Mac sent since")
        #expect(words(ledger) == 4, "the total waiting to be erased is not shown")
        ledger.answerErase(epoch: 4)
        let body = try ledger.requireBody()
        #expect(body.epoch == 4)
        #expect(body.words == 4, "dictated after the reset, it counts")
    }

    // MARK: - Lots refusés

    @Test("A batch made before a reset on another Mac: refused, this Mac empties its batch and total, takes the epoch")
    func refusedAfterAReset() throws {
        var ledger = signedIn()
        _ = try ledger.requireBody()
        dictate(&ledger, 2)
        ledger.refused(epoch: 3)
        #expect(words(ledger) == 0)
        #expect(ledger.nextStep(now: Fixture.now) == .read)
        ledger.received(Fixture.total(epoch: 3, words: 7, dictations: 1))
        #expect(words(ledger) == 7)
        #expect(ledger.nextStep(now: Fixture.now) == .done)
        dictate(&ledger, 4)
        #expect(try ledger.requireBody().epoch == 3)
    }

    @Test("A total with a new epoch means a reset elsewhere: what was made before it is dropped")
    func newEpochOnRead() {
        var ledger = signedIn()
        ledger.received(Fixture.total(epoch: 3, words: 1, dictations: 1))
        #expect(words(ledger) == 1)
        #expect(ledger.nextStep(now: Fixture.now) == .done)
    }

    @Test("The server's answer to a batch: counted, or refused with the account's epoch")
    func answer() throws {
        let refused = Data(#"{"code":"progress_reset","message":"reset","epoch":4}"#.utf8)
        #expect(try ProgressSent.read(status: 409, body: refused) == .reset(epoch: 4))
        let total = Data(#"{"account":"00000000-0000-0000-0000-00000000000a","epoch":4,"salt":"BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc=","words":1,"dictations":1,"days":{},"older_days":[],"styles":{},"apps":0,"badges":{}}"#.utf8)
        #expect(try ProgressSent.read(status: 200, body: total) == .counted(Fixture.total(epoch: 4, words: 1, dictations: 1)))
        #expect(throws: SouffleAPIError.invalidRequest) {
            try ProgressSent.read(status: 400, body: Data(#"{"code":"invalid_request","message":"days"}"#.utf8))
        }
        #expect(throws: SouffleAPIError.signedOut) { try ProgressSent.read(status: 401, body: Data()) }
        #expect(throws: SouffleAPIError.rateLimited) {
            try ProgressSent.read(status: 429, body: Data(#"{"code":"rate_limited","message":"too many batches today"}"#.utf8))
        }
        #expect(SouffleAPIError.rateLimited.mayPassOnRetry, "kept, and sent again at the next due time")
        #expect(SouffleAPIError(status: 409, body: refused) == .progressReset)
        #expect(!SouffleAPIError.progressReset.mayPassOnRetry)
    }

    // MARK: - Mac copié

    @Test("First launch: the hardware number is kept as a salted hash, never as it is")
    func firstSeen() throws {
        var ledger = signedIn()
        #expect(ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt) == .firstSeen)
        #expect(words(ledger) == 105)
        let file = try #require(String(data: try JSONEncoder().encode(ledger), encoding: .utf8))
        #expect(!file.contains("HARDWARE-1"))
        #expect(ledger.checkMachine(number: "HARDWARE-1", salt: Data(count: 32)) == .same)
        #expect(words(ledger) == 105)
    }

    @Test("Another hardware number: a copy; its batches keep their ids, the open one is sealed, nothing is dropped")
    func copied() throws {
        var ledger = signedIn()
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        let sealed = try ledger.requireBody()
        dictate(&ledger, 2)
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountB))
        dictate(&ledger, 1)
        ledger.sessionOpened()
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        var original = ledger

        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .copied)
        #expect(words(ledger) == 107, "nothing dropped")
        dictate(&ledger, 4)
        let copy = ledger.sendAll(answering: Fixture.total(epoch: 2))
        let sent = original.sendAll(answering: Fixture.total(epoch: 2))
        #expect(copy.map(\.words) == [5, 2, 4])
        #expect(copy.prefix(2).map(\.id) == sent.map(\.id), "the same batches, the same ids: the server counts each once")
        #expect(sent.map(\.words) == [5, 2])
        #expect(!sent.map(\.id).contains(copy[2].id), "dictated on the copy, its own batch")
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountB))
        #expect(try ledger.requireBody().words == 1, "the batch kept aside for another account goes too")
        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .same)
    }

    @Test("A copy signed out before its total: the batch both Macs share keeps its id, the copy's dictations go in their own")
    func copiedNewcomersSignedOut() throws {
        var ledger = signedIn()
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        ledger.sessionOpened()
        dictate(&ledger, 2)
        var original = ledger

        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .copied)
        dictate(&ledger, 4)
        ledger.sessionClosed()
        original.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        let sent = original.sendAll(answering: Fixture.total(epoch: 2))
        ledger.sessionOpened()
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        let copy = ledger.sendAll(answering: Fixture.total(epoch: 2))
        #expect(sent.map(\.words).sorted() == [2, 5])
        #expect(Set(copy.map(\.id)).isSuperset(of: sent.map(\.id)), "the server counts each shared batch once")
        #expect(copy.map(\.words).sorted() == [2, 4, 5])
    }

    @Test("Copied before its session's total, both Macs signed out before reading it: that session's batch keeps its id on both")
    func copiedNewcomersBothSignedOut() throws {
        var ledger = signedIn()
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        ledger.sessionOpened()
        dictate(&ledger, 2)
        var original = ledger

        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .copied)
        original.sessionClosed()
        ledger.sessionClosed()
        original.sessionOpened()
        original.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        ledger.sessionOpened()
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        let sent = original.sendAll(answering: Fixture.total(epoch: 2))
        let copy = ledger.sendAll(answering: Fixture.total(epoch: 2))
        #expect(sent.map(\.words).sorted() == [2, 5])
        #expect(Set(copy.map(\.id)) == Set(sent.map(\.id)), "moved to another batch on one Mac, its words would count twice")
    }

    @Test("A copy of a Mac never signed in keeps its progress for the first account, the same batch on both")
    func copiedNeverSent() throws {
        var ledger = ProgressLedger()
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        dictate(&ledger, 5)
        var original = ledger

        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .copied)
        #expect(ledger.owner == .nobody)
        dictate(&ledger, 3)
        ledger.received(Fixture.total())
        original.received(Fixture.total())
        let copy = ledger.sendAll(answering: Fixture.total())
        #expect(copy.map(\.words) == [5, 3])
        #expect(copy[0] == (try original.requireBody()))
    }

    @Test("A copy with nothing waiting to be sent: its dictations still go in batches of its own, never under the original's ids")
    func copiedWithNothingOpen() throws {
        var ledger = ProgressLedger()
        ledger.received(Fixture.total(Fixture.accountA))
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountB))
        var original = ledger

        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .copied)
        dictate(&ledger, 4)
        dictate(&original, 2)
        let copy = try ledger.requireBody()
        let sent = try original.requireBody()
        #expect(copy.id != sent.id, "one id for both would count one Mac's dictation and drop the other's")
        ledger.sent(copy.id, total: Fixture.total(Fixture.accountB))
        original.sent(sent.id, total: Fixture.total(Fixture.accountB))

        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountA))
        dictate(&ledger, 3)
        original.sessionOpened()
        original.received(Fixture.total(Fixture.accountA))
        dictate(&original, 1)
        #expect(try ledger.requireBody().id != (try original.requireBody().id), "nor in what was kept aside for another account")
    }

    @Test("No hardware number: no copy check, nothing dropped")
    func unknownNumber() {
        var ledger = signedIn()
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        #expect(ledger.checkMachine(number: nil, salt: Fixture.salt) == .unknown)
        #expect(words(ledger) == 105)
    }
}
