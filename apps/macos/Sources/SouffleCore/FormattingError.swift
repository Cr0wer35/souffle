import Foundation

/// Messages courts, affichés dans la pastille. Le détail technique part dans les logs.
public enum FormattingError: LocalizedError {
    case anthropic(AnthropicError)
    case declined

    public var errorDescription: String? {
        switch self {
        case .anthropic(.missingAPIKey): "Clé Anthropic manquante"
        case .anthropic(.keyRejected): "Clé Anthropic refusée"
        case .anthropic(.noCredit): "Crédit Anthropic épuisé"
        case .anthropic(.overloaded): "Claude surchargé, réessayez"
        // Le message du système, comme avant que la requête passe par AnthropicClient.
        case .anthropic(.offline(let error)), .anthropic(.timeout(let error)): error.localizedDescription
        case .anthropic(.server), .anthropic(.invalidRequest): "Erreur de mise en forme"
        case .declined: "Claude n’a pas suivi cette consigne"
        }
    }
}
