import Foundation

/// Ce qu'un socket doit transcrire. Notre serveur en tire les réglages de la session.
public struct TranscriptionNeeds: Equatable, Sendable {
    public let purpose: ElevenLabsRequest.Purpose
    /// Code langue ISO (« fr », « en »…) ; nil = détection automatique.
    public let language: String?
    /// Retirer hésitations et faux départs dès la transcription, quand aucun modèle ne repasse derrière.
    public let removesFillers: Bool

    public init(purpose: ElevenLabsRequest.Purpose, language: String?, removesFillers: Bool = false) {
        self.purpose = purpose
        self.language = language
        self.removesFillers = removesFillers
    }
}

/// `POST /v1/transcription/token` : demande un jeton à usage unique pour ouvrir un socket chez ElevenLabs, et ses réglages.
public struct TranscriptionTokenRequest: Encodable, Equatable, Sendable {
    public let purpose: String
    let language: String?
    let removesFillers: Bool
    /// Choisi par l'app : une réponse perdue en route laisse un jeton qu'elle peut quand même déclarer.
    public let tokenId: UUID

    public init(_ needs: TranscriptionNeeds, tokenId: UUID) {
        self.tokenId = tokenId
        language = needs.language
        removesFillers = needs.removesFillers
        purpose = switch needs.purpose {
        case .dictation: "dictation"
        case .meeting(.microphone): "meeting_mic"
        case .meeting(.system): "meeting_system"
        }
    }
}

/// Le jeton rendu par le serveur : un par socket, consommé à la connexion. Jamais journalisé ni gardé sur le disque.
public struct TranscriptionToken: Decodable, Equatable, Sendable {
    /// Un réglage de la session, « [nom, valeur] » en JSON, à mettre tel quel dans l'adresse du socket.
    public struct Setting: Decodable, Equatable, Sendable {
        public let name: String
        public let value: String

        init(name: String, value: String) {
            self.name = name
            self.value = value
        }

        public init(from decoder: any Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            name = try pair.decode(String.self)
            value = try pair.decode(String.self)
            guard pair.isAtEnd else { throw DecodingError.dataCorruptedError(in: pair, debugDescription: "Not a name and a value") }
        }
    }

    /// Sous quel nom déclarer les secondes utilisées.
    public let tokenId: UUID
    public let token: String
    /// Ce que le quota du jour laisse à ce socket : au-delà, ElevenLabs le ferme.
    public let maxSeconds: Int
    /// Comment ElevenLabs transcrit : décidé par notre serveur, jamais où va la voix.
    public let settings: [Setting]

    init(tokenId: UUID, token: String, maxSeconds: Int, settings: [Setting]) {
        self.tokenId = tokenId
        self.token = token
        self.maxSeconds = maxSeconds
        self.settings = settings
    }

    /// La réponse du serveur. Illisible, ce n'est pas `internal`, qui se redemande : chaque essai prendrait un jeton de plus.
    public static func read(_ data: Data) throws(SouffleAPIError) -> TranscriptionToken {
        do { return try SouffleAPIRequest.decode(TranscriptionToken.self, from: data) } catch { throw .unreadableAnswer }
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
