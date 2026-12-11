import Foundation

/// Trace d'une dictée réussie, sans son contenu : ni texte dicté, ni contexte.
public struct DictationRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let date: Date
    public let appName: String?
    public let words: Int
    /// Délai entre le relâchement de fn et le collage, en millisecondes.
    public let latencyMs: Int?

    public init(id: UUID = UUID(), date: Date, appName: String?, words: Int, latencyMs: Int?) {
        self.id = id
        self.date = date
        self.appName = appName
        self.words = words
        self.latencyMs = latencyMs
    }
}
