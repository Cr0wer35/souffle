import Foundation
import Testing
@testable import SouffleCore

@Suite("Billing")
struct BillingTests {
    private var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    private let now = Date(timeIntervalSince1970: 1_797_238_800) // 2026-12-14 à Paris

    private func decode(_ json: String) throws -> Billing {
        try SouffleAPIRequest.decode(Billing.self, from: Data(json.utf8))
    }

    @Test("What the server answers is read, with or without a subscription")
    func answer() throws {
        let none = try decode(#"{"is_open":true,"lifetime_left":63,"subscription":null,"can_take_offer":false}"#)
        #expect(none == Billing(isOpen: true, lifetimeLeft: 63))
        let yearly = try decode(
            #"{"is_open":true,"lifetime_left":0,"subscription":{"offer":"year","state":"active","ends_at":"2027-12-14T10:00:00Z"},"can_take_offer":false}"#)
        #expect(yearly.subscription?.title == "Abonnement par an, 84,99\u{00A0}€")
        #expect(yearly.subscription?.detail(now: now, calendar: paris) == "Prochain paiement le 14 décembre 2027.")
    }

    @Test("A state or an offer added later leaves the rest readable")
    func unknownValues() throws {
        let later = try decode(
            #"{"is_open":true,"lifetime_left":5,"subscription":{"offer":"team","state":"paused","ends_at":"2027-12-14T10:00:00Z"},"can_take_offer":false}"#)
        #expect(later.subscription?.title == "Abonnement")
        #expect(later.subscription?.detail(now: now, calendar: paris) == nil)
    }

    @Test("Each state says its date", arguments: [
        ("ending", "Arrêté. Vous parlez sans compter jusqu’au 21 décembre 2026."),
        ("card_refused", "Votre carte a été refusée. Changez-la avant le 21 décembre 2026."),
    ])
    func states(state: String, detail: String) {
        let end = Date(timeIntervalSince1970: 1_797_843_600) // 2026-12-21 à Paris
        #expect(Billing.Subscription(offer: "month", state: state, endsAt: end).detail(now: now, calendar: paris) == detail)
    }

    @Test("Past its last day, a refused card is no longer asked for before a date")
    func refusedForLong() {
        let refused = Billing.Subscription(offer: "month", state: "card_refused", endsAt: now.addingTimeInterval(-86_400))
        #expect(refused.detail(now: now, calendar: paris) == "Votre carte a été refusée. Changez-la pour parler à nouveau sans compter.")
    }

    @Test("With a subscription, whatever its state, only what the server accepts is offered", arguments: [
        "active", "ending", "card_refused",
    ])
    func offersOfASubscriber(state: String) {
        let subscription = Billing.Subscription(offer: "month", state: state, endsAt: now)
        #expect(Billing(isOpen: true, lifetimeLeft: 5, subscription: subscription).offers == [.lifetime])
        #expect(Billing(isOpen: true, lifetimeLeft: 0, subscription: subscription).offers.isEmpty)
        #expect(Billing(isOpen: true, lifetimeLeft: 5, subscription: subscription).isCardRefused == (state == "card_refused"))
    }

    @Test("The lifetime offer goes with its last place, and nothing is for sale while the server is closed")
    func offers() {
        #expect(Billing(isOpen: true, lifetimeLeft: 1).offers == [.year, .month, .lifetime])
        #expect(Billing(isOpen: true, lifetimeLeft: 0).offers == [.year, .month])
        #expect(Billing(isOpen: false, lifetimeLeft: 100).offers.isEmpty)
    }

    @Test("The places left are said as they are", arguments: [
        (100, "100\u{00A0}places"), (63, "Plus que 63\u{00A0}places"), (1, "Dernière place"),
    ])
    func places(left: Int, text: String) {
        #expect(Billing(isOpen: true, lifetimeLeft: left).placesLeft == text)
    }

    @Test("Only an encrypted web page reaches the browser", arguments: [
        ("https://checkout.stripe.com/c/pay/1", true), ("http://checkout.stripe.com/1", false),
        ("file:///etc/passwd", false), ("souffle://billing", false),
    ])
    func pages(address: String, opens: Bool) {
        #expect((StripePage(url: URL(string: address)!).safeURL != nil) == opens)
    }

    @Test("The way back from Stripe, and nothing else", arguments: [
        ("souffle://billing", BillingLink.done), ("SOUFFLE://Billing", .done), ("souffle://billing/cancelled", .cancelled),
        ("souffle://signin?token=1", nil), ("https://billing", nil),
    ] as [(String, BillingLink?)])
    func link(address: String, link: BillingLink?) {
        #expect(BillingLink(url: URL(string: address)!) == link)
    }
}
