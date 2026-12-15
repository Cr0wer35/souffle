import Foundation
import Testing
@testable import SouffleCore

@Suite("Leaving")
struct LeavingTests {
    private var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    private let end = Date(timeIntervalSince1970: 1_797_843_600) // 2026-12-21 à Paris

    @Test("What can be given back is read, to the last second of its day")
    func withdrawable() throws {
        let json = #"{"is_open":true,"lifetime_left":5,"subscription":{"offer":"month","state":"active","ends_at":"2027-01-15T10:00:00Z"},"withdraw_until":"2026-12-29T22:59:59Z","refund_cents":899,"can_take_offer":true}"#
        let billing = try SouffleAPIRequest.decode(Billing.self, from: Data(json.utf8))
        #expect(billing.refundCents == 899 && billing.canTakeOffer)
        #expect(billing.withdrawUntil.map { FrenchDay.text($0, calendar: paris) } == "29 décembre 2026")
    }

    @Test("A withdrawal says what went back, beside what is left")
    func withdrawn() throws {
        let json = #"{"refunded_cents":20798,"is_open":true,"lifetime_left":5,"subscription":null,"withdraw_until":null,"refund_cents":null,"can_take_offer":false}"#
        let done = try SouffleAPIRequest.decode(Withdrawal.self, from: Data(json.utf8))
        #expect(done == Withdrawal(refundedCents: 20_798, billing: Billing(isOpen: true, lifetimeLeft: 5)))
    }

    @Test("An amount is written to the cent", arguments: [
        (899, "8,99\u{00A0}€"), (19_900, "199\u{00A0}€"), (20_798, "207,98\u{00A0}€"), (805, "8,05\u{00A0}€"), (50, "0,50\u{00A0}€"),
    ])
    func euros(cents: Int, text: String) {
        #expect(Euros.text(cents: cents) == text)
    }

    @Test("The reason is one of the five codes of the server, or nothing")
    func reasons() throws {
        #expect(LeavingReason.allCases.map(\.rawValue) == ["too_expensive", "little_use", "missing_feature", "works_badly", "other"])
        func body(_ reason: LeavingReason?) throws -> String {
            String(decoding: try SouffleAPIRequest.encode(LeavingRequest(reason: reason)), as: UTF8.self)
        }
        #expect(try body(.littleUse) == #"{"reason":"little_use"}"#)
        #expect(try body(nil) == "{}")
    }

    @Test("Stopping is offered while something runs, and says what happens")
    func stopping() {
        func subscription(_ state: String) -> Billing.Subscription { .init(offer: "month", state: state, endsAt: end) }
        #expect(subscription("active").canStop && subscription("card_refused").canStop)
        #expect(!subscription("ending").canStop && subscription("ending").isEnding)
        #expect(!subscription("paused").canStop && !subscription("paused").isEnding)
        #expect(subscription("active").stopDetail(calendar: paris)
            == "Souffle reste à vous jusqu’au 21 décembre 2026, puis la formule gratuite.")
        #expect(subscription("card_refused").stopDetail(calendar: paris) == "Il s’arrête aussitôt, et vous ne devez rien.")
    }
}
