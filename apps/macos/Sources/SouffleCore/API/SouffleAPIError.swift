import Foundation

/// Échec d'un appel au serveur de Souffle, lu une seule fois ici et dit en français.
/// Le serveur répond `{code, message}` ; `message` est pour les développeurs, jamais affiché ni journalisé.
/// La valeur brute est le `code` du serveur : elle peut aller dans les journaux.
public enum SouffleAPIError: String, Error, Equatable, Sendable {
    case invalidRequest = "invalid_request"
    /// Lien ou code inconnu, déjà utilisé, ou bloqué après cinq codes faux.
    case invalidLink = "invalid_link"
    case expiredLink = "expired_link"
    /// Code faux ; seul le code du dernier e-mail reçu est valable.
    case invalidCode = "invalid_code"
    case rateLimited = "rate_limited"
    case signedOut = "signed_out"
    case upgradeRequired = "upgrade_required"
    case upstreamUnavailable = "upstream_unavailable"
    case `internal` = "internal"
    /// Le serveur n'a pas pu être joint (hors ligne, serveur arrêté, adresse introuvable).
    case offline
    case timeout

    /// Réponse en erreur. Un code que cette version ne connaît pas (serveur plus récent) ou un corps illisible
    /// (proxy en panne) se rabat sur le statut HTTP : une ancienne version doit toujours pouvoir lire `/v1`.
    public init(status: Int, body: Data) {
        struct Body: Decodable { let code: String }
        let code = (try? JSONDecoder().decode(Body.self, from: body))?.code
        if let code, let known = SouffleAPIError(rawValue: code), known != .offline, known != .timeout {
            self = known
            return
        }
        self = switch status {
        case 400: .invalidRequest
        case 401: .signedOut
        case 426: .upgradeRequired
        case 429: .rateLimited
        case 502, 503, 504: .upstreamUnavailable
        default: .internal
        }
    }

    /// Échec du réseau : seul le délai dépassé se distingue, tout le reste revient à « injoignable ».
    public init(_ error: URLError) {
        self = error.code == .timedOut ? .timeout : .offline
    }

    /// Phrase affichée sous le champ ou dans la pastille.
    public var message: String {
        switch self {
        case .invalidRequest:
            "Vérifiez ce que vous avez saisi, puis réessayez."
        case .invalidLink:
            "Ce lien ou ce code n’est plus valable. Demandez un nouveau lien."
        case .expiredLink:
            "Ce lien a expiré\u{00A0}: il n’est valable que 15\u{00A0}minutes. Demandez un nouveau lien."
        case .invalidCode:
            "Code incorrect. Vérifiez-le, et utilisez le code du dernier e-mail reçu."
        case .rateLimited:
            "Trop de tentatives. Patientez quelques minutes avant de réessayer."
        case .signedOut:
            "Votre session a pris fin. Reconnectez-vous."
        case .upgradeRequired:
            "Cette version de Souffle n’est plus prise en charge. Installez la dernière version."
        case .upstreamUnavailable:
            "Le service est momentanément indisponible. Réessayez dans quelques minutes."
        case .internal:
            "Une erreur est survenue de notre côté. Réessayez dans un instant."
        case .offline:
            "Impossible de joindre Souffle. Vérifiez votre connexion à Internet."
        case .timeout:
            "Souffle met trop de temps à répondre. Réessayez."
        }
    }
}

extension SouffleAPIError: LocalizedError {
    public var errorDescription: String? { message }
}
