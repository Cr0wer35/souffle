import Foundation

/// Trace d'une dictée réussie. Le texte collé n'y figure que si l'utilisateur l'a demandé ; jamais le contexte.
public struct DictationRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let date: Date
    public let appName: String?
    public let words: Int
    /// Délai entre le relâchement de fn et le collage, en millisecondes.
    public let latencyMs: Int?
    /// Durée de parole (fn maintenu ou mains libres), en millisecondes : sert aux mots par minute.
    public let speakingMs: Int?
    /// Texte collé, gardé seulement sur option.
    public private(set) var text: String?
    /// Ce qui a été entendu, avant la mise en forme : gardé et effacé avec le texte, pour signaler une dictée fausse.
    public private(set) var heard: String?

    public init(id: UUID = UUID(), date: Date, appName: String?, words: Int, latencyMs: Int?,
                speakingMs: Int? = nil, text: String? = nil, heard: String? = nil) {
        self.id = id
        self.date = date
        self.appName = appName
        self.words = words
        self.latencyMs = latencyMs
        self.speakingMs = speakingMs
        self.text = text
        self.heard = heard
    }

    /// La même trace, sans les textes.
    public func withoutText() -> DictationRecord {
        var copy = self
        copy.text = nil
        copy.heard = nil
        return copy
    }
}
