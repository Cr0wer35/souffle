import Foundation

/// Pourquoi quelqu'un part : facultatif, un choix parmi cinq, jamais ses mots. Compté par le serveur, rattaché à personne.
public enum LeavingReason: String, CaseIterable, Encodable, Sendable {
    case tooExpensive = "too_expensive"
    case littleUse = "little_use"
    case missingFeature = "missing_feature"
    case worksBadly = "works_badly"
    case other

    public var label: String {
        switch self {
        case .tooExpensive: "Trop cher"
        case .littleUse: "Je dicte peu"
        case .missingFeature: "Il manque quelque chose"
        case .worksBadly: "Ça ne marche pas bien"
        case .other: "Autre"
        }
    }
}

/// `POST /v1/billing/stop` et `/withdraw`.
public struct LeavingRequest: Encodable, Equatable, Sendable {
    public let reason: LeavingReason?

    public init(reason: LeavingReason?) {
        self.reason = reason
    }
}

/// `POST /v1/billing/withdraw` : ce qui revient sur la carte, à côté de ce que dit `GET /v1/billing` ensuite.
public struct Withdrawal: Decodable, Equatable, Sendable {
    public let refundedCents: Int
    public let billing: Billing

    private enum CodingKeys: String, CodingKey {
        case refundedCents
    }

    public init(refundedCents: Int, billing: Billing) {
        self.refundedCents = refundedCents
        self.billing = billing
    }

    public init(from decoder: Decoder) throws {
        refundedCents = try decoder.container(keyedBy: CodingKeys.self).decode(Int.self, forKey: .refundedCents)
        billing = try Billing(from: decoder)
    }
}

/// La remise pour rester. Le montant est celui du bon créé chez Stripe (`HalfPrice`, `apps/api/src/billing/offer.rs`).
public enum HalfPrice {
    public static let price = "4,49\u{00A0}€"
}

/// Une somme comme on l'écrit : « 8,99 € », « 199 € ».
public enum Euros {
    public static func text(cents: Int) -> String {
        let euros = (cents / 100).formatted(.number.locale(Locale(identifier: "fr_FR")))
        let rest = cents % 100
        return rest == 0 ? "\(euros)\u{00A0}€" : "\(euros),\(String(format: "%02d", rest))\u{00A0}€"
    }
}

/// « 12 janvier 2027 ».
public enum FrenchDay {
    public static func text(_ date: Date, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "fr_FR"), calendar: calendar, timeZone: calendar.timeZone)
        return date.formatted(style.day().month(.wide).year())
    }
}
