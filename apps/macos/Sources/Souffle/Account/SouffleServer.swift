import Foundation
import SouffleCore
import SystemConfiguration

/// Où joindre le serveur de Souffle, avec quelle version, sous quel nom de Mac.
enum SouffleServer {
    /// L'adresse publiée, sauf `defaults write com.cr0wer35.souffle serverURL http://localhost:18080`
    /// pour un serveur lancé sur ce Mac.
    static var baseURL: URL {
        UserDefaults.standard.string(forKey: "serverURL").flatMap(URL.init(string:)) ?? SouffleAPIRequest.releaseBaseURL
    }

    /// Il y a un serveur à joindre. Sinon, rien ne parle de compte : Réglages, configuration guidée, pastille et
    /// Confidentialité s'en tiennent aux clés de l'utilisateur.
    static var isAvailable: Bool {
        SouffleAPIRequest.reachesServer(at: baseURL)
    }

    /// Ni compte ni clés : quoi faire pour dicter, dans la pastille et le menu.
    static var signInMessage: String {
        isAvailable ? SouffleAPIError.signedOut.pillMessage : "Ajoutez vos clés API"
    }

    /// Version de l'app, envoyée à chaque appel. « 0.0.0 » hors paquet (binaire de développement) : le serveur
    /// la refusera, ce qui se voit tout de suite.
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// Le nom de l'ordinateur des Réglages Système (« MacBook de Claire »), 100 caractères au plus comme le serveur
    /// l'exige. Lu sans réseau, contrairement à `Host.current()`.
    static var deviceName: String {
        let name = (SCDynamicStoreCopyComputerName(nil, nil) as String?)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Mac" : String(name.prefix(100))
    }

    static var api: SouffleAPIRequest {
        SouffleAPIRequest(baseURL: baseURL, appVersion: appVersion)
    }

    static func accountClient() -> AccountClient {
        AccountClient(server: SouffleAPIClient(api: api), deviceName: deviceName)
    }

    // MARK: - Jetons de transcription

    private static let unreportedKey = "transcriptionSecondsToReport"

    /// Les jetons et leurs secondes, une seule instance pour la dictée et les réunions. Ce qui n'a pas pu être déclaré
    /// est dans les réglages de l'app : des identifiants et des secondes, jamais un jeton ni un texte.
    static let transcriptionTokens = TranscriptionTokens(server: SouffleAPIClient(api: api), saved: unreported) { entries in
        let stored = Dictionary(uniqueKeysWithValues: entries.map { ($0.key.uuidString, $0.value) })
        UserDefaults.standard.set(stored, forKey: unreportedKey)
    }

    private static var unreported: [UUID: Double] {
        let stored = UserDefaults.standard.dictionary(forKey: unreportedKey) as? [String: Double] ?? [:]
        return Dictionary(uniqueKeysWithValues: stored.compactMap { id, seconds in UUID(uuidString: id).map { ($0, seconds) } })
    }
}
