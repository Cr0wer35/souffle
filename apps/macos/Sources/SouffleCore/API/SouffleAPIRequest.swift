import Foundation

/// Requête au serveur de Souffle : adresse, en-têtes et corps, sans réseau.
/// Tous les appels à notre serveur passent par elle : chacun porte la version de l'app (en dessous du minimum, le
/// serveur répond `upgrade_required`), et la session quand il y en a une.
public struct SouffleAPIRequest: Sendable {
    public enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
        case put = "PUT"
        case delete = "DELETE"
    }

    public static let versionHeader = "X-Souffle-Version"
    /// Adresse des versions publiées. Provisoire jusqu'au déploiement (phase 5) : `.invalid` ne se résout jamais,
    /// une version publiée avant n'appelle donc jamais un inconnu, et ne propose pas de compte (`reachesServer`).
    public static let releaseBaseURL = URL(string: "https://api.souffle.invalid")!

    /// Faux tant que l'adresse est la provisoire : il n'y a pas de serveur à joindre, donc pas de compte à proposer.
    public static func reachesServer(at baseURL: URL) -> Bool {
        baseURL.host()?.hasSuffix(".invalid") == false
    }

    public let baseURL: URL
    /// `CFBundleShortVersionString` de l'app, « 0.1.0 ».
    public let appVersion: String

    public init(baseURL: URL, appVersion: String) {
        self.baseURL = baseURL
        self.appVersion = appVersion
    }

    /// `path` relatif à l'adresse du serveur, « v1/me ». `session` ajoute `Authorization: Bearer`.
    public func urlRequest(_ method: Method, _ path: String, session: String? = nil, body: Data? = nil,
                           timeout: TimeInterval = 15) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method.rawValue
        request.timeoutInterval = timeout
        request.setValue(appVersion, forHTTPHeaderField: Self.versionHeader)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let session {
            request.setValue("Bearer \(session)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    // MARK: - JSON

    /// Corps en JSON, champs en snake_case comme le serveur les attend.
    public static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(value)
    }

    /// Réponse en JSON : snake_case, dates RFC 3339 avec ou sans fraction de seconde (le serveur garde les
    /// microsecondes de PostgreSQL, que `.iso8601` refuse).
    public static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            for style in [Date.ISO8601FormatStyle(includingFractionalSeconds: true), .iso8601] {
                if let date = try? style.parse(text) { return date }
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an RFC 3339 date")
        }
        return try decoder.decode(type, from: data)
    }
}
