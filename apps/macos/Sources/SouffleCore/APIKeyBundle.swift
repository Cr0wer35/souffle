import Foundation

/// Les clés API de l'utilisateur réunies en un seul élément du Trousseau : une seule demande d'autorisation macOS
/// au lieu d'une par clé. Le contenu est un petit objet JSON, clé par nom (« elevenlabs-api-key »…).
/// La session du compte Souffle y vit aussi, sous son propre nom : elle n'est pas une clé API.
public struct APIKeyBundle: Equatable, Sendable {
    public private(set) var keys: [String: String]

    public init(keys: [String: String] = [:]) {
        self.keys = keys.filter { !$0.value.isEmpty }
    }

    /// nil si les données ne sont pas un objet JSON de chaînes : on ne remplace jamais des clés illisibles.
    public init?(data: Data) {
        guard let decoded = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        self.init(keys: decoded)
    }

    public var data: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(keys)) ?? Data("{}".utf8)
    }

    public subscript(name: String) -> String? { keys[name] }

    /// Le même paquet avec `value` pour `name` ; une valeur vide (espaces compris) retire la clé.
    public func setting(_ value: String, for name: String) -> APIKeyBundle {
        var copy = self
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.keys[name] = trimmed.isEmpty ? nil : trimmed
        return copy
    }

    /// Les clés nommées sont toutes présentes. La session n'en fait jamais partie.
    public func hasValues(for names: [String]) -> Bool {
        names.allSatisfy { keys[$0] != nil }
    }

    // MARK: - Session du compte

    public static let sessionName = "souffle-session"

    public var session: String? { keys[Self.sessionName] }

    /// Le même paquet avec cette session, ou sans session (`nil`) ; les clés API ne bougent pas.
    public func settingSession(_ token: String?) -> APIKeyBundle {
        setting(token ?? "", for: Self.sessionName)
    }
}
