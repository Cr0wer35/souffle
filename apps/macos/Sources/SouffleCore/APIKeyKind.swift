/// Les deux clés que Souffle acceptait, sous leur nom dans le Trousseau (`APIKeyBundle`).
public enum APIKeyKind: String, CaseIterable, Sendable {
    /// ElevenLabs.
    case transcription = "elevenlabs-api-key"
    /// Anthropic.
    case anthropic = "anthropic-api-key"
}
