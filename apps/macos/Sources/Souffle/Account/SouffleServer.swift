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

    static func accountClient() -> AccountClient {
        AccountClient(api: SouffleAPIRequest(baseURL: baseURL, appVersion: appVersion), deviceName: deviceName)
    }
}
