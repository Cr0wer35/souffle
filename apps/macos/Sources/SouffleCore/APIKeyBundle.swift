import Foundation

/// Les clés API de l'utilisateur réunies en un seul élément du Trousseau : une seule demande d'autorisation macOS
/// au lieu d'une par clé. Le contenu est un petit objet JSON, clé par nom (« elevenlabs-api-key »…).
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
}
