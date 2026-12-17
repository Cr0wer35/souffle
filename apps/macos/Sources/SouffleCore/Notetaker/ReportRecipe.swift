import Foundation

/// La forme d'un compte rendu. Ce qu'il affirme ne change jamais avec elle.
public enum ReportStyle: String, Codable, CaseIterable, Sendable {
    case standard
    /// Quelques lignes, sans titres ni résumé.
    case short
    /// Le déroulé de la réunion, puis les mêmes listes.
    case detailed
    /// Écrit d'après les consignes de l'utilisateur.
    case custom
}

/// Comment un compte rendu est écrit : un style et, pour `custom`, les mots de l'utilisateur. Deux comptes rendus d'une
/// même réunion avec la même recette n'en font qu'un.
public struct ReportRecipe: Codable, Hashable, Sendable {
    public static let longestInstructions = 600
    public static let standard = ReportRecipe(.standard)

    public let style: ReportStyle
    /// Vides, sauf pour `custom`.
    public let instructions: String

    /// « À ma façon » sans un mot de consigne, c'est le style standard.
    public init(_ style: ReportStyle, instructions: String = "") {
        let words = style == .custom ? String(instructions.prefix(Self.longestInstructions)).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        self.style = style == .custom && words.isEmpty ? .standard : style
        self.instructions = words
    }
}
