import Foundation
import SouffleCore
import Testing

@Suite("Progress: the first batch")
struct ProgressFirstBatchTests {
    /// Écrit par la version d'avant les comptes : un jour d'avant le comptage des mots, un jour sans compte des dictées.
    private let legacyFile = #"""
    {"activeDays":["2026-11-01","2026-12-10","2026-12-11"],"apps":["Mail","Slack"],"dictations":3,
     "dictationsByDay":["2026-12-11",2],"dictationsByStyle":{"mail":3},"unlocked":["first-breath",818577000],
     "words":42,"wordsByDay":["2026-12-10",12,"2026-12-11",30],"wordsByStyle":{"mail":42}}
    """#

    private func legacyLedger() throws -> ProgressLedger {
        try JSONDecoder().decode(ProgressLedger.self, from: Data(legacyFile.utf8))
    }

    @Test("An existing progress file is kept for the first account signed in, and nothing goes before it is known")
    func keptForTheFirstAccount() throws {
        var ledger = try legacyLedger()
        #expect(ledger.owner == .nobody)
        #expect(ledger.state == .neverSent)
        #expect(ledger.nextStep() == .read, "the account and its salt come from the total")
        ledger.received(Fixture.total(epoch: 3))
        #expect(ledger.owner == .account(Fixture.accountA))
    }

    @Test("Everything in it becomes the first batch: unknown counts are [0, 0], unknown dictations [words, 0]")
    func everythingInTheFirstBatch() throws {
        var ledger = try legacyLedger()
        ledger.received(Fixture.total(epoch: 3))
        let next = ledger.nextBody()
        let body = try #require(next)
        #expect(body.epoch == 3)
        #expect(body.words == 42)
        #expect(body.dictations == 3)
        #expect(body.days == ["2026-11-01": Fixture.counts(0, 0), "2026-12-10": Fixture.counts(12, 0),
                              "2026-12-11": Fixture.counts(30, 2)])
        #expect(body.styles == ["mail": Fixture.counts(42, 3)])
        #expect(body.apps.count == 2)
        #expect(body.badges == ["first-breath": "2026-12-10T06:30:00Z"])
    }

    @Test("Apps leave as sha256 of the account's salt and the name, never the name")
    func appsAreHashed() throws {
        var ledger = try legacyLedger()
        ledger.received(Fixture.total())
        let next = ledger.nextBody()
        let body = try #require(next)
        // printf '\x07' x 32 + 'Mail' | shasum -a 256
        #expect(body.apps.contains("3ff5e14aed1304f1e4d0829031c3859934232bba92edf47a03dbc2946f0d7195"))
        let sent = try #require(String(data: try SouffleAPIRequest.encode(body), encoding: .utf8))
        #expect(!sent.contains("Mail") && !sent.contains("Slack"))
        #expect(sent.contains(#""2026-12-10":[12,0]"#), "day keys are not touched by the snake case")
    }

    @Test("More than 400 days go in several batches, each its own id; the counts only in the first")
    func splitPast400Days() throws {
        var ledger = ProgressLedger()
        let start = Fixture.at("2025-01-01T12:00:00")
        for offset in 0..<450 {
            let date = Fixture.paris.date(byAdding: .day, value: offset, to: start)!
            ledger.record(words: 2, app: "Notes", style: .neutral, at: date, calendar: Fixture.paris)
        }
        ledger.received(Fixture.total())
        let bodies = ledger.sendAll(answering: Fixture.total())
        #expect(bodies.map(\.days.count) == [400, 50])
        #expect(bodies.map(\.words) == [900, 0])
        #expect(bodies.map(\.dictations) == [450, 0])
        #expect(Set(bodies.map(\.id)).count == 2)
        #expect(bodies[1].styles.isEmpty && bodies[1].badges.isEmpty)
        #expect(ledger.nextStep() == .done)
        #expect(ledger.state == .upToDate)
    }

    @Test("A file written by this version reads back the same")
    func roundTrip() throws {
        var ledger = try legacyLedger()
        ledger.received(Fixture.total(epoch: 2, words: 10, dictations: 1, days: ["2026-12-09": Fixture.counts(10, 1)]))
        let decoded = try JSONDecoder().decode(ProgressLedger.self, from: JSONEncoder().encode(ledger))
        #expect(decoded == ledger)
    }

    @Test("The total is read as the server writes it")
    func totalFromTheServer() throws {
        let json = #"""
        {"account":"0b9c7a52-3f4e-4f0a-9d7e-2a8b1c3d4e5f","epoch":1,"salt":"BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc=",
         "words":120,"dictations":4,"days":{"2026-12-17":[100,3],"2026-12-18":[20,1]},"older_days":[["2025-01-03",12]],
         "styles":{"mail":[120,4]},"apps":3,"badges":{"first-breath":"2026-12-17T09:30:00.123456Z"}}
        """#
        let total = try SouffleAPIRequest.decode(ProgressTotal.self, from: Data(json.utf8))
        #expect(total.salt == Fixture.salt)
        #expect(total.days["2026-12-17"] == Fixture.counts(100, 3))
        #expect(total.olderDays == [ProgressTotal.Run(first: "2025-01-03", length: 12)])
        #expect(total.styles == ["mail": Fixture.counts(120, 4)])
        #expect(total.badges["first-breath"] != nil)
    }
}
