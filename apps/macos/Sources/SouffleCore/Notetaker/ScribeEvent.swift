import Foundation

/// Un mot renvoyé par ElevenLabs Scribe, avec son locuteur et ses instants quand le serveur les donne.
public struct ScribeWord: Equatable, Sendable {
    public var text: String
    /// « speaker_0 », « speaker_1 »… ; nil quand le serveur n'a pas su dire qui parlait.
    public var speakerID: String?
    public var startSeconds: Double?
    public var endSeconds: Double?

    public init(text: String, speakerID: String? = nil, startSeconds: Double? = nil, endSeconds: Double? = nil) {
        self.text = text
        self.speakerID = speakerID
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
    }
}

/// Refus ou erreur annoncés par le serveur avant qu'il ferme la connexion.
public enum ScribeFailure: Equatable, Sendable {
    case keyRejected
    case quotaReached
    /// Trop de transcriptions en même temps pour le compte, ou service saturé : cela passe en quelques secondes.
    case busy
    case server(type: String, message: String)
}

/// Message reçu de la session de transcription en temps réel.
public enum ScribeEvent: Equatable, Sendable {
    case sessionStarted
    case partial(text: String)
    /// `segmentIndex` n'est présent qu'avec la diarisation.
    case committed(text: String, segmentIndex: Int?)
    /// Envoyé après `committed` quand `include_timestamps=true`.
    case committedWithTimestamps(text: String, words: [ScribeWord])
    /// Envoyé après chaque `committed` quand `diarize=true`, même si aucun locuteur n'a été reconnu.
    case diarized(segmentIndex: Int, text: String, words: [ScribeWord])
    case failure(ScribeFailure)
    /// Message sans effet sur la transcription (mots-clés mis à jour, type inconnu, JSON illisible).
    case ignored
}

/// Lit les messages JSON de Scribe en temps réel.
/// Doc : https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime
public enum ScribeEventDecoder {
    public static func decode(_ data: Data) -> ScribeEvent {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["message_type"] as? String else { return .ignored }
        let text = object["text"] as? String ?? ""
        switch type {
        case "session_started":
            return .sessionStarted
        case "partial_transcript":
            return .partial(text: text)
        case "committed_transcript":
            return .committed(text: text, segmentIndex: object["segment_index"] as? Int)
        case "committed_transcript_with_timestamps":
            return .committedWithTimestamps(text: text, words: words(in: object))
        case "diarized_transcript":
            guard let index = object["segment_index"] as? Int else { return .ignored }
            return .diarized(segmentIndex: index, text: text, words: words(in: object))
        default:
            return failure(type: type, object: object).map(ScribeEvent.failure) ?? .ignored
        }
    }

    /// Les refus arrivent en message avant la fermeture, pas en code HTTP.
    static func failure(type: String, object: [String: Any]) -> ScribeFailure? {
        switch type {
        case "auth_error":
            return .keyRejected
        case "quota_exceeded":
            return .quotaReached
        case "rate_limited", "queue_overflow", "resource_exhausted":
            return .busy
        case _ where type.hasSuffix("_error") || type == "unaccepted_terms" || type.hasSuffix("_limit_exceeded"):
            let message = (object["error"] as? String) ?? (object["message"] as? String) ?? type
            return .server(type: type, message: message)
        default:
            return nil
        }
    }

    /// Mots prononcés ; les espaces (« spacing ») et autres entrées sans texte sont écartés.
    private static func words(in object: [String: Any]) -> [ScribeWord] {
        let entries = object["words"] as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard let text = entry["text"] as? String, (entry["type"] as? String ?? "word") == "word",
                  !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return ScribeWord(
                text: text,
                speakerID: entry["speaker_id"] as? String,
                startSeconds: number(entry["start"]),
                endSeconds: number(entry["end"])
            )
        }
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }
}
