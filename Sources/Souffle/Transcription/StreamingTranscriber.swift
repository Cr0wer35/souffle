import Foundation

/// Fournisseur de transcription en streaming : reçoit l'audio pendant que l'utilisateur parle,
/// renvoie le texte final quand le flux audio se termine.
protocol StreamingTranscriber: Sendable {
    /// `audio` : PCM 16 kHz mono 16 bits little-endian. Le flux se termine au relâchement de fn.
    func transcribe(audio: AsyncStream<Data>) async throws -> String
}

enum TranscriptionError: LocalizedError {
    case missingAPIKey
    case server(String)
    case timedOut
    case unexpectedClose

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: "Clé de transcription manquante."
        case .server(let message): "Transcription : \(message)"
        case .timedOut: "La transcription a mis trop de temps."
        case .unexpectedClose: "Connexion de transcription interrompue."
        }
    }
}
