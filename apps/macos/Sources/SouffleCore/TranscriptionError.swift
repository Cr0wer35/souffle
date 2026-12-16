import Foundation

/// Pourquoi une transcription a échoué, pour la dictée comme pour les réunions. Messages courts, affichés dans la
/// pastille ; le détail technique part dans les logs.
public enum TranscriptionError: LocalizedError, Equatable {
    /// Avec les clés de l'utilisateur seulement.
    case keyRejected
    case quotaReached
    /// Trop de monde en même temps chez ElevenLabs : rien n'est perdu, il faut attendre un instant.
    case busy
    case connectionRefused(status: Int?)
    case server(String)
    case timedOut
    case unexpectedClose
    /// Refus ou panne du serveur de Souffle.
    case souffle(SouffleAPIError)

    public var errorDescription: String? {
        switch self {
        case .keyRejected: "Clé ElevenLabs refusée"
        case .quotaReached: "Quota ElevenLabs atteint"
        case .busy: "Trop de monde, réessayez"
        case .connectionRefused: "Transcription injoignable"
        case .server: "Erreur de transcription"
        case .timedOut: "Transcription trop lente"
        case .unexpectedClose: "Transcription interrompue"
        case .souffle(let error): error.pillMessage
        }
    }

    /// Refus annoncé par ElevenLabs. Par Souffle, la clé et le quota sont les nôtres : l'utilisateur n'a rien à régler.
    public init(_ failure: ScribeFailure, access: ServiceAccess) {
        switch failure {
        case .keyRejected: self = access.isRelayed ? .souffle(.upstreamUnavailable) : .keyRejected
        case .quotaReached: self = access.isRelayed ? .souffle(.upstreamUnavailable) : .quotaReached
        case .busy: self = .busy
        case .server(let type, _): self = .server(type)
        }
    }

    /// Erreur de connexion WebSocket → cause lisible, d'après le code HTTP de la poignée de main.
    public static func connection(status: Int?, access: ServiceAccess) -> TranscriptionError {
        switch status {
        case 401, 403: TranscriptionError(.keyRejected, access: access)
        case 429: .busy
        default: .connectionRefused(status: status)
        }
    }

    /// L'essai a échoué avant d'obtenir un jeton du serveur de Souffle : il n'a rien pris à la journée.
    public var isBeforeItsToken: Bool {
        switch self {
        case .souffle(.upstreamUnavailable): false // aussi la réponse d'ElevenLabs à un jeton déjà pris
        case .souffle: true
        default: false
        }
    }

    /// La demande elle-même est refusée : recommencer dix minutes n'y changerait rien.
    public var isRefusal: Bool {
        switch self {
        case .connectionRefused(let status?): (400..<500).contains(status) && status != 408
        case .server(let type): ["unaccepted_terms", "input_error", "invalid_request"].contains(type)
        default: false
        }
    }

    /// Rien ne sert de se reconnecter : la clé, le quota ou le compte ne le permettent pas.
    public var endsTheMeeting: Bool {
        switch self {
        case .keyRejected, .quotaReached: true
        case .souffle(let error): !error.mayPassOnRetry
        case .busy, .connectionRefused, .server, .timedOut, .unexpectedClose: false
        }
    }

    /// Une dictée dont la session n'a pas commencé peut la redemander sans rien perdre : l'audio attend. Nil quand
    /// insister ne sert à rien, ou a déjà assez duré (un peu moins de trois secondes en tout).
    public func retryDelay(after tries: Int) -> Duration? {
        guard self == .busy, tries < 3 else { return nil }
        return .milliseconds(400 << tries)
    }
}

private extension ServiceAccess {
    var isRelayed: Bool {
        if case .souffle = self { return true }
        return false
    }
}
