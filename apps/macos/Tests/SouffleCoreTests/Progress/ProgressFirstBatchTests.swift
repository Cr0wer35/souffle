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
        try Fixture.migrated(legacyFile)
    }

    @Test("An existing progress file is kept for the first account signed in, and nothing goes before it is known")
    func keptForTheFirstAccount() throws {
        var ledger = try legacyLedger()
        #expect(ledger.owner == .nobody)
        #expect(ledger.state == .neverSent)
        #expect(ledger.nextStep(now: Fixture.now) == .read, "the account and its salt come from the total")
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

    @Test("Days written in a Buddhist calendar leave as Gregorian days, with their counts")
    func buddhistDays() throws {
        let file = #"""
        {"activeDays":["2569-12-10","2569-12-11"],"apps":[],"dictations":2,"dictationsByDay":["2569-12-11",2],"unlocked":[],
         "words":42,"wordsByDay":["2569-12-10",12,"2569-12-11",30]}
        """#
        var ledger = try Fixture.migrated(file, calendar: Fixture.calendar(.buddhist))
        ledger.received(Fixture.total())
        let body = try ledger.requireBody()
        #expect(body.days == ["2026-12-10": Fixture.counts(12, 0), "2026-12-11": Fixture.counts(30, 2)])
    }

    @Test("Days written in the Japanese calendar are in the current era; a day that does not exist there is dropped alone")
    func japaneseDays() throws {
        // Reiwa 8 = 2026 ; Reiwa 1 commence le 1er mai 2019 : le 1er février de Reiwa 1 n'existe pas.
        let file = #"""
        {"activeDays":["0008-12-11","0001-02-01"],"apps":[],"dictations":3,"dictationsByDay":["0008-12-11",2],"unlocked":[],
         "words":42,"wordsByDay":["0008-12-11",30,"0001-02-01",12]}
        """#
        var ledger = try Fixture.migrated(file, calendar: Fixture.calendar(.japanese))
        ledger.received(Fixture.total())
        let body = try ledger.requireBody()
        #expect(body.days == ["2026-12-11": Fixture.counts(30, 2)])
        #expect(body.words == 42 && body.dictations == 3, "the counts stay whole")
    }

    @Test("The first batch's id comes from the file's bytes: two Macs copied before this version send it once")
    func idFromTheFile() throws {
        var one = try legacyLedger()
        var other = try legacyLedger()
        one.received(Fixture.total())
        other.received(Fixture.total())
        let id = try one.requireBody().id
        #expect(try other.requireBody().id == id)
        #expect(Array(id.uuidString)[14] == "5", "a version 5 UUID")
        #expect("89AB".contains(Array(id.uuidString)[19]), "the RFC variant")
        var changed = try Fixture.migrated(legacyFile.replacingOccurrences(of: #""words":42"#, with: #""words":43"#))
        changed.received(Fixture.total())
        #expect(try changed.requireBody().id != id)
    }

    @Test("A first batch of more than 400 days: each part's id comes from the file and the part's place")
    func idsOfTheParts() throws {
        let start = DayKey(text: "2025-01-01")!
        let days = (0..<450).map { offset -> String in
            let day = Fixture.paris.date(byAdding: .day, value: offset, to: start.noon(calendar: Fixture.paris))!
            return "\"\(DayKey(day, calendar: Fixture.paris))\""
        }
        let file = #"{"activeDays":["# + days.joined(separator: ",")
            + #"],"apps":[],"dictations":450,"unlocked":[],"words":900,"wordsByDay":[]}"#
        var one = try Fixture.migrated(file)
        var other = try Fixture.migrated(file)
        one.received(Fixture.total())
        other.received(Fixture.total())
        let ids = one.sendAll(answering: Fixture.total()).map(\.id)
        #expect(ids.count == 2 && Set(ids).count == 2)
        #expect(other.sendAll(answering: Fixture.total()).map(\.id) == ids)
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
        #expect(ledger.nextStep(now: Fixture.now) == .done)
        #expect(ledger.state == .upToDate)
    }

    // MARK: - Au lancement

    /// Deux dictées de l'historique, le 10 et le 11 décembre.
    private let history = [
        DictationRecord(date: Fixture.at("2026-12-10T09:00:00"), appName: "Mail", words: 12, latencyMs: nil),
        DictationRecord(date: Fixture.at("2026-12-11T09:00:00"), appName: "Notes", words: 30, latencyMs: nil),
    ]

    private func launch(ledger: Data? = nil, legacy: Data? = nil) throws -> ProgressLedger {
        try ProgressLedger.loaded(ledger: ledger, legacy: legacy, history: history, calendar: Fixture.paris, now: Fixture.now)
    }

    @Test("progress.json is migrated once: once the ledger exists, it is no longer read")
    func migratedOnce() throws {
        var migrated = try launch(legacy: Data(legacyFile.utf8))
        #expect(migrated.view.words == 42)
        migrated.received(Fixture.total(words: 50, dictations: 5))
        let ledger = try JSONEncoder().encode(migrated)
        #expect(try launch(ledger: ledger, legacy: Data(legacyFile.utf8)) == migrated)
    }

    @Test("The history seeds the progress only when neither file exists")
    func noReseed() throws {
        #expect(try launch().view.words == 42)
        let kept = try JSONEncoder().encode(ProgressLedger())
        #expect(try launch(ledger: kept).view.words == 0, "a ledger, even empty, is never seeded again")
        #expect(throws: DecodingError.self) { try launch(ledger: Data("{".utf8)) }
    }

    @Test("A batch seeded from the history is dropped when the account already holds dictations")
    func historySeedDropped() throws {
        var ledger = try launch()
        ledger.received(Fixture.total(words: 300, dictations: 20))
        #expect(ledger.view.words == 300, "counted already, from this Mac or another")
        #expect(ledger.nextStep(now: Fixture.now) == .done)
    }

    @Test("A batch seeded from the history is sent to an account that holds nothing yet")
    func historySeedSent() throws {
        var ledger = try launch()
        ledger.received(Fixture.total())
        let bodies = ledger.sendAll(answering: Fixture.total(words: 42, dictations: 2))
        #expect(bodies.map(\.words) == [42])
        #expect(bodies.first?.days == ["2026-12-10": Fixture.counts(12, 1), "2026-12-11": Fixture.counts(30, 1)])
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
