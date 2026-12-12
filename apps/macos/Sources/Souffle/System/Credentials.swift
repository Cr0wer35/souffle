import Foundation
import Security

/// Clés API de l'utilisateur, stockées dans le Trousseau (jamais sur disque en clair).
///
/// Lues une fois puis gardées en mémoire : chaque lecture du Trousseau peut afficher une demande
/// d'autorisation macOS et bloquer le thread principal. `preload()` au lancement fait que cette demande,
/// si elle a lieu, arrive au démarrage et jamais au milieu d'une dictée.
///
/// Seuls deux résultats sont mémorisés : clé trouvée, ou clé absente. Un refus ou une annulation de la
/// demande macOS n'est pas mémorisé : la lecture sera retentée à l'usage suivant.
@MainActor
enum Credentials {
    enum Key: String, CaseIterable {
        case transcription = "elevenlabs-api-key"
        case anthropic = "anthropic-api-key"
    }

    private static let service = "com.cr0wer35.souffle"
    private static var cache: [Key: String?] = [:]

    static var isComplete: Bool {
        Key.allCases.allSatisfy { !(get($0) ?? "").isEmpty }
    }

    static func preload() {
        Key.allCases.forEach { _ = get($0) }
    }

    /// Outils de développement (rendu des écrans) : clés tenues pour absentes, le Trousseau n'est jamais lu.
    /// Un binaire non signé qui le lit déclenche une demande macOS par clé.
    static func disableKeychainForTools() {
        Key.allCases.forEach { cache[$0] = .some(nil) }
    }

    static func get(_ key: Key) -> String? {
        if let cached = cache[key] { return cached }
        switch read(key) {
        case .found(let value):
            cache[key] = .some(value)
            return value
        case .missing:
            cache[key] = .some(nil)
            return nil
        case .failed(let status):
            Log.credentials.error("Keychain read failed for \(key.rawValue, privacy: .public): OSStatus \(status, privacy: .public)")
            return nil
        }
    }

    /// Enregistre la clé (ou la supprime si `value` est vide). Renvoie false si le Trousseau a refusé :
    /// l'appelant doit alors le dire, la clé n'est pas gardée en mémoire.
    @discardableResult
    static func set(_ value: String, for key: Key) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = trimmed.isEmpty ? delete(key) : write(trimmed, for: key)
        guard status == errSecSuccess else {
            Log.credentials.error("Keychain write failed for \(key.rawValue, privacy: .public): OSStatus \(status, privacy: .public)")
            return false
        }
        cache[key] = .some(trimmed.isEmpty ? nil : trimmed)
        return true
    }

    // MARK: - Trousseau

    private enum ReadResult {
        case found(String)
        case missing
        case failed(OSStatus)
    }

    private static func read(_ key: Key) -> ReadResult {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else { return .failed(status) }
            return .found(value)
        case errSecItemNotFound:
            return .missing
        default:
            return .failed(status)
        }
    }

    /// Met à jour l'élément s'il existe, sinon le crée.
    private static func write(_ value: String, for key: Key) -> OSStatus {
        let data = Data(value.utf8)
        let update = SecItemUpdate(baseQuery(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard update == errSecItemNotFound else { return update }
        var item = baseQuery(key)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil)
    }

    private static func delete(_ key: Key) -> OSStatus {
        let status = SecItemDelete(baseQuery(key) as CFDictionary)
        return status == errSecItemNotFound ? errSecSuccess : status
    }

    private static func baseQuery(_ key: Key) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
    }
}
