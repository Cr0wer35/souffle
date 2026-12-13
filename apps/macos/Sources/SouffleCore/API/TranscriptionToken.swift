import Foundation

/// `POST /v1/transcription/token` : demande un jeton à usage unique pour ouvrir un socket chez ElevenLabs.
public struct TranscriptionTokenRequest: Encodable, Equatable, Sendable {
    public let purpose: String
    /// Choisi par l'app : une réponse perdue en route laisse un jeton qu'elle peut quand même déclarer.
    public let tokenId: UUID

    public init(purpose: ElevenLabsRequest.Purpose, tokenId: UUID) {
        self.tokenId = tokenId
        self.purpose = switch purpose {
        case .dictation: "dictation"
        case .meeting(.microphone): "meeting_mic"
        case .meeting(.system): "meeting_system"
        }
    }
}

/// Le jeton rendu par le serveur : un par socket, consommé à la connexion. Jamais journalisé ni gardé sur le disque.
public struct TranscriptionToken: Decodable, Equatable, Sendable {
    /// Sous quel nom déclarer les secondes utilisées.
    public let tokenId: UUID
    public let token: String
    /// Ce que le quota du jour laisse à ce socket : au-delà, ElevenLabs le ferme.
    public let maxSeconds: Int

    public init(tokenId: UUID, token: String, maxSeconds: Int) {
        self.tokenId = tokenId
        self.token = token
        self.maxSeconds = maxSeconds
    }

    /// Quand finir une dictée de nous-mêmes, quelques secondes avant que le socket ne se ferme : ce qui a été dit est
    /// collé au lieu d'être perdu.
    public var dictationLimit: Duration {
        .seconds(max(maxSeconds - 5, maxSeconds / 2))
    }

    /// Le socket s'est fermé parce que son jeton était épuisé, et non sur une panne. Tombé aussitôt ouvert, c'est une
    /// panne même avec un jeton très court.
    public func wasUsedUp(after elapsed: Duration) -> Bool {
        elapsed >= .seconds(max(maxSeconds - 2, 1))
    }
}

/// `POST /v1/transcription/usage` : les secondes d'audio envoyées avec un jeton. Le serveur garde la première
/// déclaration, plafonnée par ce que le jeton permettait.
public struct TranscriptionUsage: Encodable, Equatable, Sendable {
    public let tokenId: UUID
    public let seconds: Double

    public init(tokenId: UUID, seconds: Double) {
        self.tokenId = tokenId
        self.seconds = seconds
    }
}
