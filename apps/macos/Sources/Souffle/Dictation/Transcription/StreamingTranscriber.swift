import Foundation

/// Fournisseur de transcription en streaming : reçoit l'audio pendant que l'utilisateur parle,
/// renvoie le texte final quand le flux audio se termine.
protocol StreamingTranscriber: Sendable {
    /// `audio` : PCM 16 kHz mono 16 bits little-endian. Le flux se termine au relâchement de fn.
    func transcribe(audio: AsyncStream<Data>) async throws -> String
}
