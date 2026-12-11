import Foundation

/// Raccourci vocal : dire « mon LinkedIn » colle l'URL complète.
public struct Snippet: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var trigger: String
    public var expansion: String

    public init(id: UUID = UUID(), trigger: String, expansion: String) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
    }
}

/// Remplace les déclencheurs par leur texte, après la mise en forme, comme le fait Wispr Flow :
/// le résultat est exact, quoi que Claude ait fait de la ponctuation autour.
///
/// Un seul passage : un texte collé n'est jamais lui-même relu (une signature qui contient « mon LinkedIn »
/// reste telle quelle). Casse, accents, apostrophes et espaces multiples ne comptent pas.
public enum SnippetExpander {
    public static func expand(_ text: String, with snippets: [Snippet]) -> String {
        let usable = snippets
            .filter { !key($0.trigger).isEmpty && !$0.expansion.isEmpty }
            // Le plus long d'abord : « mon e-mail pro » avant « mon e-mail ».
            .sorted { key($0.trigger).count > key($1.trigger).count }
        guard !usable.isEmpty else { return text }

        // Dictée réduite à un seul déclencheur : le texte du snippet, tel quel, sans ponctuation ajoutée.
        let leading = String(text.prefix { $0 == " " })
        let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?…:;\"'«»“”\n"))
        if let whole = usable.first(where: { key($0.trigger) == key(bare) }) {
            return leading + whole.expansion
        }

        // Recherche sur une copie repliée (accents, apostrophes) de même longueur, remplacement sur l'original.
        let original = text.precomposedStringWithCanonicalMapping
        let folded = fold(original)
        guard folded.utf16.count == original.utf16.count, let regex = regex(for: usable) else { return text }
        let source = original as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: folded, range: NSRange(location: 0, length: source.length)) {
            guard let group = (1...4).map(match.range(at:)).first(where: { $0.location != NSNotFound }) else { continue }
            let matched = (folded as NSString).substring(with: group)
            guard let snippet = usable.first(where: { key($0.trigger) == key(matched) }) else { continue }
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += snippet.expansion
            cursor = match.range.location + match.range.length
        }
        result += source.substring(from: cursor)
        return result
    }

    /// Groupes 1 à 3 : déclencheur entre guillemets appariés (« », “ ”, ""), guillemets retirés ; 4 : en mots entiers.
    private static func regex(for snippets: [Snippet]) -> NSRegularExpression? {
        let alternatives = snippets.map { snippet in
            fold(snippet.trigger.precomposedStringWithCanonicalMapping)
                .split(whereSeparator: \.isWhitespace)
                .map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: "[ \\t]+")
        }.joined(separator: "|")
        let pattern = #"«[ \t]*("# + alternatives + #")[ \t]*»|“[ \t]*("# + alternatives + #")[ \t]*”|"[ \t]*("#
            + alternatives + #")[ \t]*"|(?<![\p{L}\p{N}])("# + alternatives + #")(?![\p{L}\p{N}])"#
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// Accents et apostrophe typographique repliés, caractère pour caractère (la longueur ne change pas).
    private static func fold(_ text: String) -> String {
        String(text.map { character -> Character in
            if character == "’" { return "'" }
            let base = String(character).folding(options: .diacriticInsensitive, locale: nil)
            return base.count == 1 ? Character(base) : character
        })
    }

    /// Forme de comparaison : repliée, en minuscules, espaces réduits.
    private static func key(_ text: String) -> String {
        fold(text.precomposedStringWithCanonicalMapping).lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
