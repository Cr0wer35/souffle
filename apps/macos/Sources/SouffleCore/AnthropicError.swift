import Foundation

/// Pourquoi une requête à Claude a échoué. Le message vu par l'utilisateur est choisi par chaque usage
/// (pastille de la dictée, barre des menus de la correction en direct).
public enum AnthropicError: Error, Equatable, Sendable {
    /// Refus ou panne du serveur de Souffle, qui relaie la requête, ou serveur injoignable.
    case souffle(SouffleAPIError)
    /// Claude a commencé à répondre, puis s'est arrêté : trop de monde.
    case overloaded
    /// Claude a commencé à répondre, puis s'est arrêté.
    case interrupted

    public init(_ error: URLError) {
        self = .souffle(SouffleAPIError(error))
    }
}
