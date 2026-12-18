import Foundation

/// progress.json tel que les versions d'avant les comptes l'écrivaient : des compteurs, des jours, des noms d'apps et
/// des badges ; jamais de texte. Seulement lu, pour devenir le premier lot envoyé au compte (`ProgressBatch(legacy:)`).
public struct ProgressSnapshot: Decodable, Equatable, Sendable {
    public let words: Int
    public let dictations: Int
    public let activeDays: Set<DayKey>
    public let apps: Set<String>
    /// Mots par jour des 371 derniers jours ; les plus anciens ne sont que dans `activeDays`.
    public let wordsByDay: [DayKey: Int]
    /// Dictées par jour, gardées comme `wordsByDay` ; vide pour les jours d'avant cette version.
    public let dictationsByDay: [DayKey: Int]
    public let unlocked: [Achievement: Date]
    /// Mots et dictées par style d'app (messages, e-mails, prompts…), pour l'usage par type d'app.
    public let wordsByStyle: [AppStyle: Int]
    public let dictationsByStyle: [AppStyle: Int]

    private enum CodingKeys: String, CodingKey {
        case words, dictations, activeDays, apps, wordsByDay, dictationsByDay, unlocked, wordsByStyle, dictationsByStyle
    }

    // Les fichiers d'avant les styles n'ont pas ces compteurs : ils se lisent avec des compteurs vides.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        words = try container.decode(Int.self, forKey: .words)
        dictations = try container.decode(Int.self, forKey: .dictations)
        activeDays = try container.decode(Set<DayKey>.self, forKey: .activeDays)
        apps = try container.decode(Set<String>.self, forKey: .apps)
        wordsByDay = try container.decode([DayKey: Int].self, forKey: .wordsByDay)
        unlocked = try container.decode([Achievement: Date].self, forKey: .unlocked)
        wordsByStyle = try container.decodeIfPresent([AppStyle: Int].self, forKey: .wordsByStyle) ?? [:]
        dictationsByStyle = try container.decodeIfPresent([AppStyle: Int].self, forKey: .dictationsByStyle) ?? [:]
        dictationsByDay = try container.decodeIfPresent([DayKey: Int].self, forKey: .dictationsByDay) ?? [:]
    }
}
