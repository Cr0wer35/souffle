import Foundation

/// Commandes dites pendant la dictée (« nouvelle ligne », « nouveau paragraphe »), appliquées par le code
/// pour qu'elles marchent pareil à chaque fois, avec ou sans mise en forme par Claude.
///
/// Une commande n'est reconnue qu'en début de texte, en début de ligne ou après une ponctuation, et
/// seulement suivie d'une ponctuation, d'un saut de ligne ou de la fin : « une nouvelle ligne de métro » reste
/// du texte. Les commandes peuvent s'enchaîner (« nouveau paragraphe. nouvelle ligne. »).
public enum SpokenCommands {
    private static let paragraph = ["nouveau paragraphe", "new paragraph"]
    private static let lineBreak = ["retour à la ligne", "nouvelle ligne", "à la ligne", "new line"]

    private static let regex: NSRegularExpression? = {
        func alternatives(_ words: [String]) -> String {
            words.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        }
        // 1 : ce qui précède (gardé, sauf une virgule) ; 2 : paragraphe ; 3 : ligne.
        // Espaces horizontaux seulement : un saut de ligne déjà inséré sert d'ancre à la commande suivante.
        let pattern = #"(^|[.!?…]|[,;:]|\n)[ \t]*(?:("# + alternatives(paragraph) + #")|("# + alternatives(lineBreak)
            + #"))[ \t]*(?:[.,;:!?…]+[ \t]*|(?=\n)|$)"#
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    public static func apply(_ transcript: String) -> String {
        guard let regex else { return transcript }
        var text = transcript
        // Une commande consommée cache parfois l'ancre de la suivante : on repasse tant qu'il en reste.
        for _ in 0..<8 {
            let replaced = replaceOnce(text, regex: regex)
            if replaced == text { break }
            text = replaced
        }
        return capitalizingLineStarts(text.trimmingCharacters(in: CharacterSet(charactersIn: " \t")))
    }

    private static func replaceOnce(_ text: String, regex: NSRegularExpression) -> String {
        var result = text
        // De la fin vers le début : les positions restent valides.
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: result), let before = Range(match.range(at: 1), in: result) else { continue }
            let anchor = String(result[before])
            let kept = [",", ";", ":"].contains(anchor) ? "" : anchor
            let lineBreak = match.range(at: 2).location != NSNotFound ? "\n\n" : "\n"
            result.replaceSubrange(whole, with: kept + lineBreak)
        }
        return result
    }

    /// Une nouvelle ligne commence par une majuscule, comme après un point. La première ligne n'est pas
    /// touchée : sa casse dépend du texte avant le curseur (`Typography`).
    private static func capitalizingLineStarts(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
            .map { index, line in
                guard index > 0, let first = line.first, first.isLowercase else { return String(line) }
                // Une seule lettre en majuscule : « ß » ne devient pas « SS ».
                let upper = String(first).uppercased()
                return (upper.count == 1 ? upper : String(first)) + line.dropFirst()
            }
            .joined(separator: "\n")
    }

    /// Claude rend son texte sans les sauts de ligne en tête et en fin : on remet ceux que l'utilisateur a dictés.
    public static func restoringEdgeBreaks(of source: String, in formatted: String) -> String {
        let leading = String(source.prefix { $0 == "\n" })
        let trailing = String(source.reversed().prefix { $0 == "\n" })
        let body = formatted.trimmingCharacters(in: .newlines)
        return leading + body + trailing
    }
}
