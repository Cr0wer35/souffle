import Foundation

/// Réponse du modèle à une demande de correction : faut-il corriger, et le paragraphe corrigé.
public struct CorrectionReply: Equatable, Sendable, Decodable {
    public let shouldCorrect: Bool
    public let corrected: String

    public init(shouldCorrect: Bool, corrected: String) {
        self.shouldCorrect = shouldCorrect
        self.corrected = corrected
    }

    enum CodingKeys: String, CodingKey {
        case shouldCorrect = "should_correct"
        case corrected
    }

    /// Lit l'objet JSON dans le texte du modèle, même entouré de balises de code ou d'une phrase.
    /// nil si aucun objet valide : rien n'est alors montré.
    public static func parse(_ modelText: String) -> CorrectionReply? {
        guard let open = modelText.firstIndex(of: "{"), let close = modelText.lastIndex(of: "}"), open < close else {
            return nil
        }
        let json = Data(modelText[open...close].utf8)
        return try? JSONDecoder().decode(CorrectionReply.self, from: json)
    }
}
