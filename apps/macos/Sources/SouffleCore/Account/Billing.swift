import Foundation

/// Ce qui s'achète. Les montants sont ceux des prix créés chez Stripe (`apps/api/deploy/stripe-setup.sh`) : les changer aux
/// deux endroits.
public enum Offer: String, CaseIterable, Codable, Sendable {
    case year, month, lifetime

    public var name: String {
        switch self {
        case .year: "Par an"
        case .month: "Par mois"
        case .lifetime: "À vie"
        }
    }

    public var price: String {
        switch self {
        case .year: "84,99\u{00A0}€"
        case .month: "8,99\u{00A0}€"
        case .lifetime: "199\u{00A0}€"
        }
    }

    public var detail: String {
        switch self {
        case .year: "7,08\u{00A0}€ par mois, 22\u{00A0}€\u{00A0}de\u{00A0}moins"
        case .month: "Arrêt en deux clics"
        case .lifetime: "Une seule fois, pour toujours"
        }
    }
}

/// `GET /v1/billing` : ce que ce compte peut acheter, et l'abonnement en cours.
public struct Billing: Decodable, Equatable, Sendable {
    public static let lifetimePlaces = 100

    /// Faux tant que le serveur n'a rien à vendre : aucune offre n'est montrée.
    public let isOpen: Bool
    public let lifetimeLeft: Int
    public let subscription: Subscription?
    /// La dernière seconde pour renoncer à un achat et être remboursé ; nil passé les 14 jours, ou sans achat.
    public let withdrawUntil: Date?
    /// Ce qui revient alors sur la carte, en centimes.
    public let refundCents: Int?
    /// Deux mois à moitié prix pour rester, une seule fois.
    public let canTakeOffer: Bool
    /// La dernière rétractation, tant que son argent n'est pas parti, puis un jour encore.
    public let refund: Refund?

    public init(isOpen: Bool, lifetimeLeft: Int, subscription: Subscription? = nil, withdrawUntil: Date? = nil,
                refundCents: Int? = nil, canTakeOffer: Bool = false, refund: Refund? = nil) {
        self.isOpen = isOpen
        self.lifetimeLeft = lifetimeLeft
        self.subscription = subscription
        self.withdrawUntil = withdrawUntil
        self.refundCents = refundCents
        self.canTakeOffer = canTakeOffer
        self.refund = refund
    }

    private enum CodingKeys: String, CodingKey {
        case isOpen, lifetimeLeft, subscription, withdrawUntil, refundCents, canTakeOffer
        case refund = "withdrawal"
    }

    /// `withdrawal` du serveur : demandée à temps, elle va au bout sans rien refaire, au plus tard à `owedBy`.
    public struct Refund: Decodable, Equatable, Sendable {
        /// `pending` tant que l'argent n'est pas parti, `sent` ensuite ; en texte, pour lire une valeur ajoutée plus tard.
        public let state: String
        public let cents: Int
        public let owedBy: Date

        public init(state: String, cents: Int, owedBy: Date) {
            self.state = state
            self.cents = cents
            self.owedBy = owedBy
        }

        public var isPending: Bool { state == "pending" }

        /// Ce que la personne lit, une fois sa demande faite.
        public func said(calendar: Calendar = .current) -> String {
            isPending
                ? "Le remboursement de \(Euros.text(cents: cents)) est en cours\u{00A0}: vous le recevez au plus tard le \(FrenchDay.text(owedBy, calendar: calendar)), sans rien refaire."
                : "\(Euros.text(cents: cents)) remboursés, sous 5 à 10\u{00A0}jours ouvrés selon votre banque."
        }
    }

    /// L'offre à vie disparaît avec sa dernière place. Avec un abonnement, même arrêté ou en attente d'une carte, elle
    /// est la seule que le serveur accepte.
    public var offers: [Offer] {
        guard isOpen else { return [] }
        return Offer.allCases.filter { $0 == .lifetime ? lifetimeLeft > 0 : subscription == nil }
    }

    public var isCardRefused: Bool { subscription?.isCardRefused == true }

    /// Le vrai nombre, jamais arrondi ni inventé.
    public var placesLeft: String {
        switch lifetimeLeft {
        case Self.lifetimePlaces...: "\(lifetimeLeft)\u{00A0}places"
        case 1: "Dernière place"
        default: "Plus que \(lifetimeLeft)\u{00A0}places"
        }
    }

    public struct Subscription: Decodable, Equatable, Sendable {
        /// En texte, comme `Account.plan` : une valeur ajoutée plus tard ne doit pas empêcher de lire le reste.
        public let offer: String
        public let state: String
        public let endsAt: Date

        public init(offer: String, state: String, endsAt: Date) {
            self.offer = offer
            self.state = state
            self.endsAt = endsAt
        }

        public var isCardRefused: Bool { state == "card_refused" }
        /// Arrêté, mais encore à soi jusqu'à la fin de ce qui est payé.
        public var isEnding: Bool { state == "ending" }
        public var canStop: Bool { state == "active" || isCardRefused }

        public var title: String {
            switch Offer(rawValue: offer) {
            case .year: "Abonnement par an, \(Offer.year.price)"
            case .month: "Abonnement par mois, \(Offer.month.price)"
            case .lifetime, nil: "Abonnement"
            }
        }

        public func detail(now: Date, calendar: Calendar = .current) -> String? {
            let day = FrenchDay.text(endsAt, calendar: calendar)
            return switch state {
            case "active": "Prochain paiement le \(day)."
            case "ending": "Arrêté. Vous parlez sans compter jusqu’au \(day)."
            case "card_refused" where endsAt > now: "Votre carte a été refusée. Changez-la avant le \(day)."
            case "card_refused": "Votre carte a été refusée. Changez-la pour parler à nouveau sans compter."
            default: nil
            }
        }

        /// Ce qui se passe en résiliant maintenant.
        public func stopDetail(calendar: Calendar = .current) -> String {
            isCardRefused
                ? "Il s’arrête aussitôt, et vous ne devez rien."
                : "Souffle reste à vous jusqu’au \(FrenchDay.text(endsAt, calendar: calendar)), puis la formule gratuite."
        }
    }
}

/// `POST /v1/billing/checkout`.
public struct CheckoutRequest: Encodable, Equatable, Sendable {
    public let offer: Offer

    public init(offer: Offer) {
        self.offer = offer
    }
}

/// Une page de Stripe, à ouvrir dans le navigateur.
public struct StripePage: Decodable, Equatable, Sendable {
    public let url: URL

    /// Le navigateur ouvre tout ce qu'on lui donne : seule une page web chiffrée y va.
    public var safeURL: URL? {
        url.scheme?.lowercased() == "https" && url.host() != nil ? url : nil
    }
}

/// `souffle://billing` : la page où Stripe renvoie rouvre Souffle. N'accorde rien : le compte est relu.
public enum BillingLink: Equatable, Sendable {
    case done
    case cancelled

    public init?(url: URL) {
        guard url.scheme?.lowercased() == SignInLink.scheme, url.host()?.lowercased() == "billing" else { return nil }
        self = url.path() == "/cancelled" ? .cancelled : .done
    }
}
