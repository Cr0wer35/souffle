import Foundation

/// L'ouverture d'une session ElevenLabs Scribe en temps réel, pour la dictée comme pour les réunions. Comment elle transcrit
/// est dit par notre serveur, avec le jeton (`TranscriptionToken.settings`) ; où va la voix est écrit ici, et seulement ici.
/// Doc : https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
public enum ElevenLabsRequest {
    /// Ce que la session transcrit : le découpage et les mots datés en dépendent.
    public enum Purpose: Hashable, Sendable {
        /// Commit manuel au relâchement de la touche ; sans horodatage.
        case dictation
        /// Découpage par détection de voix ; le micro avec ses mots datés, le son du Mac avec ses locuteurs.
        case meeting(TranscriptSource)
    }

    /// `keyterms` : les mots du dictionnaire personnel vers lesquels orienter la transcription (facturés en plus s'il y en a).
    /// Ajoutés ici : notre serveur ne les reçoit pas pour transcrire.
    /// Le jeton ouvre un seul socket ; il est dans l'adresse, qui ne va donc jamais dans un journal.
    public static func urlRequest(token: TranscriptionToken, keyterms: [String]) -> URLRequest {
        var components = URLComponents(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
        components.queryItems = token.settings.map { URLQueryItem(name: $0.name, value: $0.value) }
            + keyterms.map { URLQueryItem(name: "keyterms", value: $0) }
            + [URLQueryItem(name: "token", value: token.token)]
        // URLComponents laisse « + » tel quel ; côté serveur il se lit comme une espace (« C++ » → « C  »).
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return URLRequest(url: components.url!)
    }

    /// Un morceau d'audio à envoyer ; `commit` demande au serveur de valider ce qu'il a entendu jusque-là.
    public static func audioMessage(_ pcm: Data, commit: Bool) -> String {
        let payload: [String: Any] = [
            "message_type": "input_audio_chunk",
            "audio_base_64": pcm.base64EncodedString(),
            "commit": commit,
            "sample_rate": 16_000,
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return String(decoding: data, as: UTF8.self)
    }
}
