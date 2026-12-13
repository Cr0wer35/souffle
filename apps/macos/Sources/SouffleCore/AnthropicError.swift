import Foundation

/// Pourquoi une requête à Claude a échoué. Le message vu par l'utilisateur est choisi par chaque usage
/// (pastille de la dictée, barre des menus de la correction en direct).
public enum AnthropicError: Error, Equatable, Sendable {
    case keyRejected
    case noCredit
    case overloaded
    /// Pas de réseau (ou requête coupée) ; l'erreur système est gardée pour son message.
    case offline(URLError)
    case timeout(URLError)
    case server(status: Int)
    case invalidRequest(message: String)
    /// Refus ou panne du serveur de Souffle, qui relaie la requête quand l'utilisateur n'a pas ses propres clés.
    case souffle(SouffleAPIError)

    /// Une réponse HTTP autre que 200, d'après son statut et le message d'erreur de l'API.
    public init(status: Int, message: String) {
        switch status {
        case 400 where message.localizedCaseInsensitiveContains("thinking"): self = .invalidRequest(message: message)
        case 401, 403: self = .keyRejected
        case 400 where message.localizedCaseInsensitiveContains("credit"): self = .noCredit
        case 429, 529: self = .overloaded
        default: self = .server(status: status)
        }
    }

    public init(_ error: URLError) {
        self = error.code == .timedOut ? .timeout(error) : .offline(error)
    }

    /// L'échec du réseau, du côté de celui qui a été appelé : Souffle, ou Anthropic directement.
    public init(_ error: URLError, access: ServiceAccess) {
        switch access {
        case .ownKeys: self.init(error)
        case .souffle, .missing: self = .souffle(SouffleAPIError(error))
        }
    }

    /// Requête refusée à cause du réglage de réflexion.
    var mentionsThinking: Bool {
        if case .invalidRequest = self { return true }
        return false
    }
}
