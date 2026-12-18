import Foundation
import SouffleCore
import Testing

@Suite("Progress: what the server accepts of a batch")
struct ProgressBoundsTests {
    private func dictate(_ ledger: inout ProgressLedger, _ words: Int, at text: String) {
        ledger.record(words: words, app: nil, style: .neutral, at: Fixture.at(text), calendar: Fixture.paris)
    }

    @Test("A day before 2020, a day three days ahead and a badge of 2019 are left out; words and dictations go whole")
    func outOfBoundsLeftOut() throws {
        var ledger = ProgressLedger()
        dictate(&ledger, 5, at: "2019-12-31T12:00:00")
        dictate(&ledger, 2, at: "2026-12-18T12:00:00")
        dictate(&ledger, 3, at: "2026-12-20T12:00:00")
        dictate(&ledger, 7, at: "2026-12-21T12:00:00")
        ledger.received(Fixture.total())
        guard case .send(let body, let leftOut) = ledger.nextStep(now: Fixture.now) else {
            Issue.record("a batch to send")
            return
        }
        #expect(body.days == ["2026-12-18": Fixture.counts(2, 1), "2026-12-20": Fixture.counts(3, 1)],
                "UTC today + 2 is kept, + 3 is not, nor 2019")
        #expect(body.badges["first-breath"] == nil, "earned in 2019")
        #expect(body.words == 17 && body.dictations == 4)
        #expect(body.styles == ["neutral": Fixture.counts(17, 4)])
        #expect(leftOut == 3)
    }

    @Test("A batch within the bounds leaves whole")
    func withinBounds() throws {
        var ledger = ProgressLedger()
        dictate(&ledger, 5, at: "2026-12-18T12:00:00")
        ledger.received(Fixture.total())
        guard case .send(let body, let leftOut) = ledger.nextStep(now: Fixture.now) else {
            Issue.record("a batch to send")
            return
        }
        #expect(body.days.count == 1 && body.badges.count == 1)
        #expect(leftOut == 0)
    }
}
