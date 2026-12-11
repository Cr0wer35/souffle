import Foundation

/// Trace d'une dictée réussie. Le texte collé n'y figure que si l'utilisateur l'a demandé ; jamais le contexte.
public struct DictationRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let date: Date
    public let appName: String?
    public let words: Int
    /// Délai entre le relâchement de fn et le collage, en millisecondes.
    public let latencyMs: Int?
    /// Texte collé, gardé seulement sur option.
    public private(set) var text: String?

    public init(id: UUID = UUID(), date: Date, appName: String?, words: Int, latencyMs: Int?, text: String? = nil) {
        self.id = id
        self.date = date
        self.appName = appName
        self.words = words
        self.latencyMs = latencyMs
        self.text = text
    }

    /// La même trace, sans le texte.
    public func withoutText() -> DictationRecord {
        var copy = self
        copy.text = nil
        return copy
    }
}
