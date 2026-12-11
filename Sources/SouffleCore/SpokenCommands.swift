import Foundation

/// Commandes dites pendant la dictée (« nouvelle ligne », « nouveau paragraphe »), appliquées par le code
/// pour qu'elles marchent pareil à chaque fois, avec ou sans mise en forme par Claude.
///
/// Une commande n'est reconnue qu'en début de texte ou après une ponctuation, et seulement suivie d'une
/// ponctuation ou de la fin : « une nouvelle ligne de métro » reste du texte.
public enum SpokenCommands {
    private static let lineBreak = ["nouvelle ligne", "retour à la ligne", "à la ligne", "new line", "newline"]
    private static let paragraph = ["nouveau paragraphe", "new paragraph"]

    public static func apply(_ transcript: String) -> String {
        var text = transcript
        text = replace(paragraph, in: text, with: "\n\n")
        text = replace(lineBreak, in: text, with: "\n")
        return capitalizingLineStarts(text)
    }

    private static func replace(_ commands: [String], in text: String, with breakText: String) -> String {
        let alternatives = commands.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        // Avant : début du texte ou ponctuation (une virgule avant la commande est retirée, un point gardé).
        // Après : ponctuation ou fin, retirées avec les espaces.
        let pattern = #"(^|[.!?…]|[,;:])\s*(?:"# + alternatives + #")\s*(?:[.,;:!?…]+\s*|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        var result = text
        // De la fin vers le début : les positions restent valides.
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: result), let before = Range(match.range(at: 1), in: result) else { continue }
            let kept = [",", ";", ":"].contains(String(result[before])) ? "" : String(result[before])
            result.replaceSubrange(whole, with: kept + breakText)
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    /// Une nouvelle ligne commence par une majuscule, comme après un point. La première ligne n'est pas
    /// touchée : sa casse dépend du texte avant le curseur (`Typography`).
    private static func capitalizingLineStarts(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
            .map { index, line in index == 0 ? String(line) : line.prefix(1).uppercased() + line.dropFirst() }
            .joined(separator: "\n")
    }
}
