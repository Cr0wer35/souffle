import Foundation

/// Ce que Souffle garde dans le Trousseau, en un seul élément : une seule demande d'autorisation macOS. Le contenu est un
/// petit objet JSON, clé par nom : la session du compte, et les clés API de qui en avait (« elevenlabs-api-key »…). Ces clés
/// ne servent plus qu'à savoir à qui le dire (`awaitsAnswer`) ; une app plus ancienne les retrouve.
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

    // MARK: - Les clés ne servent plus

    /// Il faut encore demander à cette personne si ses textes peuvent passer par notre serveur.
    public func awaitsAnswer(_ answer: KeysAnswer?) -> Bool {
        switch answer {
        case .accepted: false
        case .owed: true
        case nil: APIKeyKind.allCases.allSatisfy { keys[$0.rawValue] != nil }
        }
    }

    /// Le même paquet sans les clés ; la session reste.
    public func erasingKeys() -> APIKeyBundle {
        APIKeyKind.allCases.reduce(self) { $0.setting("", for: $1.rawValue) }
    }

    // MARK: - Session du compte

    public static let sessionName = "souffle-session"

    public var session: String? { keys[Self.sessionName] }

    /// Le même paquet avec cette session, ou sans session (`nil`) ; les clés API ne bougent pas.
    public func settingSession(_ token: String?) -> APIKeyBundle {
        setting(token ?? "", for: Self.sessionName)
    }
}

/// Ce qu'a répondu, sur ce Mac, qui avait ses deux clés ; rien tant qu'il n'a ni répondu ni effacé ses clés.
public enum KeysAnswer: String, Sendable {
    /// Clés effacées sans avoir répondu : plus rien d'autre ne dit qu'il faut encore demander.
    case owed
    case accepted
}
