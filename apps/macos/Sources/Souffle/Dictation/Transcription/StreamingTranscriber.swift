import Foundation
import SouffleCore

/// Fournisseur de transcription en streaming : reçoit l'audio pendant que l'utilisateur parle,
/// renvoie le texte final quand le flux audio se termine.
protocol StreamingTranscriber: Sendable {
    /// `audio` : PCM 16 kHz mono 16 bits little-endian. Le flux se termine au relâchement de fn.
    func transcribe(audio: AsyncStream<Data>) async throws -> String
}

/// Messages courts, affichés dans la pastille. Le détail technique part dans les logs.
enum TranscriptionError: LocalizedError {
    case missingAPIKey
    case keyRejected
    case quotaReached
    case connectionRefused(status: Int?)
    case server(String)
    case timedOut
    case unexpectedClose

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: "Clé ElevenLabs manquante"
        case .keyRejected: "Clé ElevenLabs refusée"
        case .quotaReached: "Quota ElevenLabs atteint"
        case .connectionRefused: "Transcription injoignable"
        case .server: "Erreur de transcription"
        case .timedOut: "Transcription trop lente"
        case .unexpectedClose: "Transcription interrompue"
        }
    }

    /// Refus annoncé par le serveur de transcription, pour la dictée comme pour les réunions.
    init(_ failure: ScribeFailure) {
        switch failure {
        case .keyRejected: self = .keyRejected
        case .quotaReached: self = .quotaReached
        case .server(let type, _): self = .server(type)
        }
    }

    /// Erreur de connexion WebSocket → cause lisible, d'après le code HTTP de la poignée de main.
    static func connection(status: Int?) -> TranscriptionError {
        switch status {
        case 401, 403: .keyRejected
        case 429: .quotaReached
        default: .connectionRefused(status: status)
        }
    }
}
