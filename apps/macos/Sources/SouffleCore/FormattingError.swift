import Foundation

/// Messages courts, affichés dans la pastille. Le détail technique part dans les logs.
public enum FormattingError: LocalizedError {
    case anthropic(AnthropicError)
    case declined

    public var errorDescription: String? {
        switch self {
        case .anthropic(.souffle(let error)): error.pillMessage
        case .anthropic(.overloaded): "Trop de demandes, réessayez"
        case .anthropic(.interrupted): "Erreur de mise en forme"
        case .declined: "Consigne non suivie, réessayez"
        }
    }
}
