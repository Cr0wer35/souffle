import Foundation

/// Mots et dictées d'un jour ou d'un style ; `[mots, dictées]` dans le JSON, comme le serveur l'écrit.
public struct ProgressCounts: Codable, Equatable, Sendable {
    public var words: Int
    public var dictations: Int

    public static let zero = ProgressCounts(words: 0, dictations: 0)

    public init(words: Int, dictations: Int) {
        self.words = words
        self.dictations = dictations
    }

    public init(from decoder: Decoder) throws {
        var pair = try decoder.unkeyedContainer()
        words = try pair.decode(Int.self)
        dictations = try pair.decode(Int.self)
    }

    public func encode(to encoder: Encoder) throws {
        var pair = encoder.unkeyedContainer()
        try pair.encode(words)
        try pair.encode(dictations)
    }

    static func + (lhs: ProgressCounts, rhs: ProgressCounts) -> ProgressCounts {
        ProgressCounts(words: lhs.words + rhs.words, dictations: lhs.dictations + rhs.dictations)
    }
}

/// Le total d'un compte, tel que le serveur le rend (`GET /v1/me/progress`, et après chaque lot envoyé), gardé tel quel
/// dans progress.json : un lancement sans réseau garde la série. Des nombres et des jours, jamais un nom d'app.
public struct ProgressTotal: Codable, Equatable, Sendable {
    /// Des jours actifs consécutifs d'avant les 371 derniers : `["2025-01-03", 12]`.
    public struct Run: Codable, Equatable, Sendable {
        public let first: String
        public let length: Int

        public init(first: String, length: Int) {
            self.first = first
            self.length = length
        }

        public init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            first = try pair.decode(String.self)
            length = try pair.decode(Int.self)
        }

        public func encode(to encoder: Encoder) throws {
            var pair = encoder.unkeyedContainer()
            try pair.encode(first)
            try pair.encode(length)
        }
    }

    public let account: UUID
    /// Le numéro de remise à zéro du compte : un lot fait avant la dernière est refusé.
    public let epoch: Int
    /// Tiré par le serveur pour le compte, le même sur chaque Mac : les apps partent salées avec lui.
    public let salt: Data
    public let words: Int
    public let dictations: Int
    /// Les jours actifs des 371 derniers, « 2026-12-17 ». `[0, 0]` : actif, sans compte connu.
    public let days: [String: ProgressCounts]
    public let olderDays: [Run]
    /// Par style d'app ; un style que cette version ne connaît pas est gardé, sans être montré.
    public let styles: [String: ProgressCounts]
    /// Le nombre d'apps différentes, tous Mac réunis.
    public let apps: Int
    public let badges: [String: Date]

    public init(account: UUID, epoch: Int, salt: Data, words: Int = 0, dictations: Int = 0,
                days: [String: ProgressCounts] = [:], olderDays: [Run] = [], styles: [String: ProgressCounts] = [:],
                apps: Int = 0, badges: [String: Date] = [:]) {
        self.account = account
        self.epoch = epoch
        self.salt = salt
        self.words = words
        self.dictations = dictations
        self.days = days
        self.olderDays = olderDays
        self.styles = styles
        self.apps = apps
        self.badges = badges
    }
}


/// Ce que le serveur répond à un lot.
public enum ProgressSent: Equatable, Sendable {
    /// Compté maintenant, ou déjà compté avant : rien n'est ajouté deux fois.
    case counted(ProgressTotal)
    /// Fait avant la dernière remise à zéro du compte, dont voici le numéro : le lot ne compte pas.
    case reset(epoch: Int)

    /// `status` et corps de la réponse ; toute autre erreur sort comme les autres appels au serveur. Un refus
    /// `rate_limited` (plus de lots en un jour qu'un Mac n'en envoie) sort comme une panne du réseau : tout est gardé, et
    /// renvoyé à l'heure du prochain envoi.
    public static func read(status: Int, body: Data) throws(SouffleAPIError) -> ProgressSent {
        if (200..<300).contains(status) {
            do { return .counted(try SouffleAPIRequest.decode(ProgressTotal.self, from: body)) } catch { throw .unreadableAnswer }
        }
        let failure = SouffleAPIError(status: status, body: body)
        if failure == .progressReset, let epoch = SouffleAPIError.resetEpoch(in: body) { return .reset(epoch: epoch) }
        throw failure
    }
}
