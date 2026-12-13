import Foundation

/// Fournisseur d'une clé API, reconnu à son préfixe. La valeur brute est son nom dans le Trousseau (`APIKeyBundle`).
public enum APIKeyKind: String, CaseIterable, Sendable {
    /// ElevenLabs (transcription) : `sk_…`
    case transcription = "elevenlabs-api-key"
    /// Anthropic (mise en forme) : `sk-ant-…`
    case anthropic = "anthropic-api-key"

    /// `nil` si le texte ne ressemble à aucune des deux clés. Les espaces autour sont ignorés.
    public init?(recognizing text: String) {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // L'ordre compte : « sk-ant- » ne commence pas par « sk_ », mais on teste le plus précis d'abord.
        if key.hasPrefix("sk-ant-"), key.count > "sk-ant-".count {
            self = .anthropic
        } else if key.hasPrefix("sk_"), key.count > "sk_".count {
            self = .transcription
        } else {
            return nil
        }
    }
}
