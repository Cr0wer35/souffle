import Foundation
import Security
import SouffleCore

/// Clés API de l'utilisateur, stockées dans le Trousseau (jamais sur disque en clair).
///
/// Les deux clés tiennent dans un seul élément (`APIKeyBundle`) : quand macOS demande l'autorisation de le lire
/// (signature changée), il ne le demande qu'une fois. Lu une fois puis gardé en mémoire : `preload()` au lancement
/// fait que cette demande arrive au démarrage, jamais au milieu d'une dictée.
///
/// Un refus ou une annulation de la demande macOS n'est pas mémorisé : la lecture sera retentée à l'usage suivant.
/// Tant que le paquet n'a pas pu être lu, aucune écriture : elle effacerait l'autre clé.
@MainActor
enum Credentials {
    typealias Key = APIKeyKind

    private static let service = "com.cr0wer35.souffle"
    /// Élément unique qui porte toutes les clés.
    private static let bundleAccount = "api-keys"
    private static var cache: APIKeyBundle?

    /// Avec quoi transcrire et mettre en forme, relu à chaque usage : la session, si rien n'attend de réponse.
    static var access: ServiceAccess {
        access(with: loaded())
    }

    /// Le même, sans jamais lire le Trousseau : à interroger en boucle sans rouvrir une demande macOS refusée.
    static var loadedAccess: ServiceAccess {
        access(with: cache)
    }

    private static func access(with bundle: APIKeyBundle?) -> ServiceAccess {
        bundle.map { ServiceAccess($0, keysAnswer: Preferences.keysAnswer) } ?? .missing
    }

    // MARK: - Les clés ne servent plus (`KeysRetirement`)

    /// Cette personne avait ses deux clés et n'a pas encore accepté notre serveur. Ne lit pas le Trousseau.
    static var awaitsKeysAnswer: Bool {
        cache?.awaitsAnswer(Preferences.keysAnswer) ?? false
    }

    /// Il reste une clé à effacer. Ne lit pas le Trousseau.
    static var holdsKeys: Bool {
        cache.map { $0 != $0.erasingKeys() } ?? false
    }

    /// Efface les clés, et elles seules. Renvoie false si le Trousseau a refusé.
    static func eraseKeys() -> Bool {
        guard store("api-keys", { $0.erasingKeys() }) else { return false }
        // Ceux d'avant le paquet, si leur migration n'avait pas pu finir.
        return Key.allCases.allSatisfy { delete(account: $0.rawValue) == errSecSuccess }
    }

    static func preload() {
        _ = loaded()
    }

    /// Outils de développement (rendu des écrans) : clés tenues pour absentes, le Trousseau n'est jamais lu.
    static func disableKeychainForTools() {
        cache = APIKeyBundle()
    }

    static func get(_ key: Key) -> String? {
        loaded()?[key.rawValue]
    }

    /// Enregistre la clé (ou la retire si `value` est vide). Renvoie false si le Trousseau a refusé, ou si les clés
    /// existantes n'ont pas pu être lues : l'appelant doit alors le dire.
    @discardableResult
    static func set(_ value: String, for key: Key) -> Bool {
        store(key.rawValue) { $0.setting(value, for: key.rawValue) }
    }

    // MARK: - Session du compte Souffle

    /// Jeton de session du compte, dans le même élément que les clés : aucune nouvelle demande macOS.
    /// Hors de `Key` : la migration des anciens éléments ne le voit pas.
    static var session: String? {
        loaded()?.session
    }

    /// Enregistre la session (ou la retire avec `nil`). Renvoie false comme `set` : Trousseau refusé ou illisible.
    @discardableResult
    static func setSession(_ token: String?) -> Bool {
        store(APIKeyBundle.sessionName) { $0.settingSession(token) }
    }

    /// Réécrit le paquet entier à partir de celui déjà lu : jamais d'écriture tant qu'il n'a pas pu être lu.
    private static func store(_ name: String, _ change: (APIKeyBundle) -> APIKeyBundle) -> Bool {
        guard let current = loaded() else { return false }
        let updated = change(current)
        let status = write(updated.data, account: bundleAccount)
        guard status == errSecSuccess else {
            Log.credentials.error("Keychain write failed for \(name, privacy: .public): OSStatus \(status, privacy: .public)")
            return false
        }
        cache = updated
        return true
    }

    // MARK: - Lecture et migration

    /// Le paquet de clés, lu une fois. nil si le Trousseau a refusé ou si l'élément est illisible.
    private static func loaded() -> APIKeyBundle? {
        if let cache { return cache }
        switch read(account: bundleAccount) {
        case .found(let data):
            guard let bundle = APIKeyBundle(data: data) else {
                Log.credentials.error("Keychain item api-keys unreadable")
                return nil
            }
            cache = bundle
        case .missing:
            cache = migrateLegacyItems()
        case .failed(let status):
            Log.credentials.error("Keychain read failed for api-keys: OSStatus \(status, privacy: .public)")
            return nil
        }
        return cache
    }

    /// Avant ce paquet, chaque clé avait son propre élément. On les réunit une fois, puis on retire les anciens.
    /// Si l'écriture échoue, les anciens éléments restent et la migration sera retentée au prochain lancement.
    private static func migrateLegacyItems() -> APIKeyBundle {
        var bundle = APIKeyBundle()
        for key in Key.allCases {
            if case .found(let data) = read(account: key.rawValue), let value = String(data: data, encoding: .utf8) {
                bundle = bundle.setting(value, for: key.rawValue)
            }
        }
        guard !bundle.keys.isEmpty else { return bundle }
        let status = write(bundle.data, account: bundleAccount)
        guard status == errSecSuccess else {
            Log.credentials.error("Keychain migration write failed: OSStatus \(status, privacy: .public)")
            return bundle
        }
        Key.allCases.forEach { _ = delete(account: $0.rawValue) }
        Log.credentials.info("API keys moved into one Keychain item")
        return bundle
    }

    // MARK: - Trousseau

    private enum ReadResult {
        case found(Data)
        case missing
        case failed(OSStatus)
    }

    private static func read(account: String) -> ReadResult {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return .failed(status) }
            return .found(data)
        case errSecItemNotFound:
            return .missing
        default:
            return .failed(status)
        }
    }

    /// Met à jour l'élément s'il existe, sinon le crée.
    private static func write(_ data: Data, account: String) -> OSStatus {
        let update = SecItemUpdate(baseQuery(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard update == errSecItemNotFound else { return update }
        var item = baseQuery(account)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil)
    }

    private static func delete(account: String) -> OSStatus {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        return status == errSecItemNotFound ? errSecSuccess : status
    }

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
