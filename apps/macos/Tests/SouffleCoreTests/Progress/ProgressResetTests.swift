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

    @Test("Signed in: everything empties at once, and the server is erased before any batch")
    func eraseEverywhere() throws {
        var ledger = signedIn()
        ledger.eraseEverywhere()
        #expect(words(ledger) == 0)
        #expect(ledger.view.unlocked.isEmpty)
        #expect(ledger.state == .erased)
        dictate(&ledger, 3)
        #expect(ledger.nextStep() == .erase(epoch: 2))
        #expect(ledger.nextStep() == .erase(epoch: 2), "no answer, no network: still first")
        ledger.erased(epoch: 3)
        let body = try ledger.requireBody()
        #expect(body.epoch == 3, "made after the reset, it counts in the new epoch")
        #expect(body.words == 3)
        ledger.sent(body.id, total: Fixture.total(epoch: 3, words: 3, dictations: 1))
        #expect(ledger.nextStep() == .done)
        #expect(words(ledger) == 3)
    }

    @Test("Signed out, progress already with an account: emptied here, erased on the server at the next sign-in, first")
    func eraseWhileSignedOut() throws {
        var ledger = signedIn()
        #expect(ledger.belongsToAnAccount)
        ledger.eraseEverywhere()
        #expect(words(ledger) == 0)
        #expect(ledger.state == .erased)
        ledger.sessionOpened()
        dictate(&ledger, 3)
        #expect(ledger.nextStep() == .read)
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))
        #expect(words(ledger) == 3, "the total waiting to be erased is not shown again")
        #expect(ledger.nextStep() == .erase(epoch: 2))
        ledger.erased(epoch: 3)
        #expect(try ledger.requireBody().epoch == 3)
    }

    @Test("Never sent: emptied here, nothing to erase on a server")
    func eraseNeverSent() {
        var ledger = ProgressLedger()
        dictate(&ledger)
        #expect(!ledger.belongsToAnAccount)
        ledger.eraseEverywhere()
        #expect(words(ledger) == 0)
        #expect(ledger.state == .neverSent)
    }

    @Test("A reset made elsewhere while an erase waits here: nothing more is erased")
    func resetElsewhereFirst() {
        var ledger = signedIn()
        ledger.eraseEverywhere()
        ledger.received(Fixture.total(epoch: 3, words: 8, dictations: 1))
        #expect(ledger.state == .upToDate)
        #expect(ledger.nextStep() == .done)
        #expect(words(ledger) == 8)
    }

    // MARK: - Lots refusés

    @Test("A batch made before a reset on another Mac: refused, this Mac empties its batch and total, takes the epoch")
    func refusedAfterAReset() throws {
        var ledger = signedIn()
        _ = try ledger.requireBody()
        dictate(&ledger, 2)
        ledger.refused(epoch: 3)
        #expect(words(ledger) == 0)
        #expect(ledger.nextStep() == .read)
        ledger.received(Fixture.total(epoch: 3, words: 7, dictations: 1))
        #expect(words(ledger) == 7)
        #expect(ledger.nextStep() == .done)
        dictate(&ledger, 4)
        #expect(try ledger.requireBody().epoch == 3)
    }

    @Test("A total with a new epoch means a reset elsewhere: what was made before it is dropped")
    func newEpochOnRead() {
        var ledger = signedIn()
        ledger.received(Fixture.total(epoch: 3, words: 1, dictations: 1))
        #expect(words(ledger) == 1)
        #expect(ledger.nextStep() == .done)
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

    @Test("Another hardware number: a copy; the batches carried over are dropped, the total kept")
    func copied() throws {
        var ledger = signedIn()
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        _ = try ledger.requireBody()
        dictate(&ledger, 2)
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountB))
        dictate(&ledger, 1)
        ledger.sessionOpened()
        ledger.received(Fixture.total(epoch: 2, words: 100, dictations: 10))

        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .copied)
        #expect(words(ledger) == 100, "the total stays, the batches go: the Mac they came from sends them")
        #expect(ledger.nextStep() == .done)
        ledger.sessionOpened()
        ledger.received(Fixture.total(Fixture.accountB))
        #expect(ledger.nextStep() == .done, "the batches kept aside for another account go too")
        #expect(ledger.checkMachine(number: "HARDWARE-2", salt: Fixture.salt) == .same)
    }

    @Test("No hardware number: no copy check, nothing dropped")
    func unknownNumber() {
        var ledger = signedIn()
        ledger.checkMachine(number: "HARDWARE-1", salt: Fixture.salt)
        #expect(ledger.checkMachine(number: nil, salt: Fixture.salt) == .unknown)
        #expect(words(ledger) == 105)
    }
}
