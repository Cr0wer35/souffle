import Foundation

/// Le compte Souffle, tel que le serveur le décrit (`GET /v1/me`, et après la connexion).
public struct Account: Decodable, Equatable, Sendable {
    public let email: String
    public let trialEndsAt: Date
    /// Gardé en texte : une offre ajoutée plus tard ne doit pas empêcher une ancienne version de lire le compte.
    public let plan: String
    /// Seulement après l'essai, sans abonnement.
    public let freeWeek: FreeWeek?

    public init(email: String, trialEndsAt: Date, plan: String, freeWeek: FreeWeek? = nil) {
        self.email = email
        self.trialEndsAt = trialEndsAt
        self.plan = plan
        self.freeWeek = freeWeek
    }
}

/// `POST /v1/auth/link` : envoie un lien et un code à cette adresse. Le serveur répond la même chose, compte ou pas.
public struct SignInLinkRequest: Encodable, Equatable, Sendable {
    public let email: String
    public let deviceName: String

    public init(email: String, deviceName: String) {
        self.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceName = deviceName
    }
}

/// Réponse de `POST /v1/auth/link` : le code de cet e-mail ne vaut qu'avec cet identifiant, que seule l'app qui a demandé
/// connaît. Personne d'autre ne peut donc user les essais de quelqu'un.
public struct SignInLinkResponse: Decodable, Equatable, Sendable {
    public let requestId: UUID
}

/// Ce qui prouve que l'adresse est à vous : le lien ouvert sur ce Mac, ou le code lu sur un autre appareil.
public enum SignInProof: Equatable, Sendable {
    case link(token: String)
    case code(requestId: UUID, code: String)
}

/// `POST /v1/auth/session` : `{token}` ou `{request_id, code}`, avec l'appareil et la version de l'app.
public struct SessionRequest: Encodable, Equatable, Sendable {
    public let proof: SignInProof
    public let deviceName: String
    public let appVersion: String

    public init(proof: SignInProof, deviceName: String, appVersion: String) {
        self.proof = proof
        self.deviceName = deviceName
        self.appVersion = appVersion
    }

    private enum CodingKeys: String, CodingKey {
        case token, requestId, code, deviceName, appVersion
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch proof {
        case .link(let token):
            try container.encode(token, forKey: .token)
        case .code(let requestId, let code):
            try container.encode(requestId, forKey: .requestId)
            try container.encode(code, forKey: .code)
        }
        try container.encode(deviceName, forKey: .deviceName)
        try container.encode(appVersion, forKey: .appVersion)
    }
}

/// Réponse de `POST /v1/auth/session` : la session à garder dans le Trousseau, et le compte.
public struct SessionResponse: Decodable, Equatable, Sendable {
    public let session: String
    public let account: Account
}
