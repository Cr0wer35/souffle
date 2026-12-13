import Foundation

/// La requête d'ouverture d'une session ElevenLabs Scribe en temps réel, pour la dictée comme pour les réunions.
/// Doc : https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
public struct ElevenLabsRequest: Equatable, Sendable {
    /// Ce que la session transcrit : le découpage et les mots datés en dépendent.
    public enum Purpose: Equatable, Sendable {
        /// Commit manuel au relâchement de la touche ; sans horodatage.
        case dictation
        /// Découpage par détection de voix ; le micro avec ses mots datés, le son du Mac avec ses locuteurs.
        case meeting(TranscriptSource)
    }

    public var purpose: Purpose
    /// Code langue ISO (« fr », « en »…) ; nil = détection automatique.
    public var languageCode: String?
    /// Mots du dictionnaire personnel vers lesquels orienter la transcription (facturés en plus s'il y en a).
    public var keyterms: [String]
    /// Retirer hésitations et faux départs côté ElevenLabs, quand Claude ne repasse pas derrière.
    public var removesFillers: Bool
    public var modelID: String

    public init(purpose: Purpose, languageCode: String?, keyterms: [String] = [], removesFillers: Bool = false,
                modelID: String = "scribe_v3_live") {
        self.purpose = purpose
        self.languageCode = languageCode
        self.keyterms = keyterms
        self.removesFillers = removesFillers
        self.modelID = modelID
    }

    public var url: URL { url(token: nil) }

    /// `token` : jeton à usage unique du serveur de Souffle, à la place de la clé.
    private func url(token: String?) -> URL {
        var components = URLComponents(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
        var items = [
            URLQueryItem(name: "model_id", value: modelID),
            URLQueryItem(name: "audio_format", value: "pcm_16000"),
        ]
        if let languageCode {
            items.append(URLQueryItem(name: "language_code", value: languageCode))
        }
        items += keyterms.map { URLQueryItem(name: "keyterms", value: $0) }
        if removesFillers {
            items.append(URLQueryItem(name: "no_verbatim", value: "true"))
        }
        switch purpose {
        case .dictation:
            break
        case .meeting(.microphone):
            items += [URLQueryItem(name: "commit_strategy", value: "vad"), URLQueryItem(name: "include_timestamps", value: "true")]
        case .meeting(.system):
            items += [URLQueryItem(name: "commit_strategy", value: "vad"), URLQueryItem(name: "diarize", value: "true")]
        }
        if let token { items.append(URLQueryItem(name: "token", value: token)) }
        components.queryItems = items
        // URLComponents laisse « + » tel quel ; côté serveur il se lit comme une espace (« C++ » → « C  »).
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    public func urlRequest(apiKey: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        return request
    }

    /// Le jeton ouvre un seul socket ; il est dans l'adresse, qui ne va donc jamais dans un journal.
    public func urlRequest(token: String) -> URLRequest {
        URLRequest(url: url(token: token))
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
