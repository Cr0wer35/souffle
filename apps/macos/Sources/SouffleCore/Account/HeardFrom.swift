import Foundation

/// `PUT /v1/me/source` : la réponse à « Comment avez-vous connu Souffle ? », facultative, gardée avec le compte et
/// effacée avec lui. Les mots d'« Autre » ne vont jamais dans un journal.
public struct HeardFrom: Encodable, Equatable, Sendable {
    /// Les six réponses, dans l'ordre de l'écran ; les codes sont ceux du serveur (`auth::source`).
    public enum Source: String, CaseIterable, Encodable, Sendable {
        case google
        case wordOfMouth = "word_of_mouth"
        case linkedin
        case article
        /// Une association ou un professionnel de santé.
        case association
        case other
    }

    /// Ce que le serveur accepte, compté comme lui (en points de code Unicode).
    public static let detailLimit = 80

    public let source: Source
    /// Les mots d'« Autre » seulement, sans espaces autour, jamais vides.
    public let detail: String?

    public init(_ source: Source, detail: String? = nil) {
        self.source = source
        let words = detail.map { Self.clamped($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? ""
        self.detail = source == .other && !words.isEmpty ? words : nil
    }

    /// Coupe à `detailLimit` points de code, sans casser une lettre accentuée : le serveur compte les points de code,
    /// l'écran les lettres, et un « é » décomposé en vaut deux.
    public static func clamped(_ text: String) -> String {
        var kept = ""
        var scalars = 0
        for character in text {
            scalars += character.unicodeScalars.count
            guard scalars <= detailLimit else { break }
            kept.append(character)
        }
        return kept
    }
}
