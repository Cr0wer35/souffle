import Foundation

/// Où en est une réunion enregistrée. Valeur brute courte : elle est écrite telle quelle sur disque.
public enum MeetingStatus: String, Codable, Sendable {
    /// Enregistrement en cours ; une réunion restée dans cet état au lancement a été interrompue par un plantage.
    case recording
    case transcribed
    case notesReady = "notes_ready"
    case notesFailed = "notes_failed"
    /// Arrêtée sans « Arrêter » : plantage, micro ou son perdu, connexion perdue pour de bon. Le texte reçu est gardé.
    case interrupted
}

/// Une réunion : quand, avec quel service, ce qui a été dit, et les notes si elles sont écrites.
/// Pas de `Codable` : le format sur disque est celui du stockage (colonnes en millisecondes), pas celui de Swift.
public struct MeetingRecord: Equatable, Sendable, Identifiable {
    public let id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    public var platform: CallPlatform?
    public var title: String
    public var status: MeetingStatus
    public var segments: [TranscriptSegment]
    public var gaps: [TranscriptGap]
    public var notes: MeetingNotes?
    /// Noms donnés aux voix du son du Mac, par numéro de voix (`speakerIndex`) : valent pour toute la réunion.
    public var speakerNames: [Int: String]
    /// Pourquoi la dernière demande de notes a échoué (libellé court, sans contenu de la réunion) ; nil après des
    /// notes écrites.
    public var notesFailure: String?
    /// Ce que l'utilisateur a noté lui-même pendant l'appel ou après, tel quel.
    public var userNotes: String

    public init(id: UUID = UUID(), startedAt: Date, endedAt: Date? = nil, platform: CallPlatform? = nil,
                title: String, status: MeetingStatus = .recording, segments: [TranscriptSegment] = [],
                gaps: [TranscriptGap] = [], notes: MeetingNotes? = nil, speakerNames: [Int: String] = [:],
                notesFailure: String? = nil, userNotes: String = "") {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.platform = platform
        self.title = title
        self.status = status
        self.segments = segments
        self.gaps = gaps
        self.notes = notes
        self.speakerNames = speakerNames
        self.notesFailure = notesFailure
        self.userNotes = userNotes
    }

    /// Titre donné à l'enregistrement, avant les notes : « Appel Google Meet », ou « Réunion ».
    public static func defaultTitle(platform: CallPlatform?) -> String {
        platform.map { "Appel \($0.displayName)" } ?? "Réunion"
    }

    public var wordCount: Int {
        segments.reduce(0) { $0 + $1.wordCount }
    }

    /// Ce qui se lit, se copie et se résume : les prises de parole, sans l'écho des haut-parleurs dans le micro.
    public var turns: [SpeakerTurn] {
        SpeakerTurn.turns(from: EchoFilter.withoutEcho(segments))
    }
}

/// Ligne de la liste des réunions : ce qu'il faut pour l'afficher, sans la transcription.
public struct MeetingSummary: Equatable, Sendable, Identifiable {
    public let id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    public var platform: CallPlatform?
    public var title: String
    public var status: MeetingStatus
    public var wordCount: Int
    public var hasNotes: Bool

    /// Pour un stockage qui lit la ligne sans charger la transcription.
    public init(id: UUID, startedAt: Date, endedAt: Date?, platform: CallPlatform?, title: String,
                status: MeetingStatus, wordCount: Int, hasNotes: Bool) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.platform = platform
        self.title = title
        self.status = status
        self.wordCount = wordCount
        self.hasNotes = hasNotes
    }

    public init(_ record: MeetingRecord) {
        self.init(id: record.id, startedAt: record.startedAt, endedAt: record.endedAt, platform: record.platform,
                  title: record.title, status: record.status, wordCount: record.wordCount, hasNotes: record.notes != nil)
    }
}
