import Foundation
import Security

/// Clés API de l'utilisateur, stockées dans le Trousseau (jamais sur disque en clair).
enum Credentials {
    enum Key: String {
        case transcription = "elevenlabs-api-key"
        case anthropic = "anthropic-api-key"
    }

    private static let service = "com.cr0wer35.souffle"

    static var isComplete: Bool {
        !(get(.transcription) ?? "").isEmpty && !(get(.anthropic) ?? "").isEmpty
    }

    static func get(_ key: Key) -> String? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for key: Key) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery(key) as CFDictionary)
        guard !trimmed.isEmpty else { return }
        var item = baseQuery(key)
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    private static func baseQuery(_ key: Key) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
    }
}
