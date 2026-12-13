import Foundation

/// Réponse du modèle à une demande de correction : faut-il corriger, le paragraphe corrigé, et chaque changement avec
/// sa catégorie (« accord », « conjugaison »…), montrée sur la carte d'un mot souligné.
public struct CorrectionReply: Equatable, Sendable, Decodable {
    /// Un changement tel que le modèle le décrit. `category` est nil si elle n'est pas l'une de `categories`.
    public struct Change: Equatable, Sendable {
        public let from: String
        public let to: String
        public let category: String?

        public init(from: String, to: String, category: String?) {
            self.from = from
            self.to = to
            self.category = category
        }
    }

    /// Les seules catégories affichées : courtes, en français.
    public static let categories = ["accord", "conjugaison", "accent", "typographie", "homophone", "orthographe"]

    public let shouldCorrect: Bool
    public let corrected: String
    public let changes: [Change]
    /// Le dernier mot, peut-être encore en train d'être tapé, n'a pas été touché (`CorrectionRestraint`) : la ligne sera
    /// redemandée une fois ce mot fini.
    public let holdsLastWord: Bool

    public init(shouldCorrect: Bool, corrected: String, changes: [Change] = [], holdsLastWord: Bool = false) {
        self.shouldCorrect = shouldCorrect
        self.corrected = corrected
        self.changes = changes
        self.holdsLastWord = holdsLastWord
    }

    enum CodingKeys: String, CodingKey {
        case shouldCorrect = "should_correct"
        case corrected
        case changes
    }

    /// La liste des changements est un plus : absente ou mal formée, la correction reste lisible, sans catégories.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shouldCorrect = try container.decode(Bool.self, forKey: .shouldCorrect)
        corrected = try container.decode(String.self, forKey: .corrected)
        let raw = (try? container.decodeIfPresent([RawChange].self, forKey: .changes)) ?? nil
        changes = (raw ?? []).map { Change(from: $0.from, to: $0.to, category: Self.category($0.category)) }
        holdsLastWord = false
    }

    private struct RawChange: Decodable {
        let from: String
        let to: String
        let category: String?
    }

    private static func category(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        return categories.contains(value) ? value : nil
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
