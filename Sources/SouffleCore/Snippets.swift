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
public enum SnippetExpander {
    public static func expand(_ text: String, with snippets: [Snippet]) -> String {
        let usable = snippets
            .map { Snippet(id: $0.id, trigger: $0.trigger.trimmingCharacters(in: .whitespacesAndNewlines), expansion: $0.expansion) }
            .filter { !$0.trigger.isEmpty && !$0.expansion.isEmpty }
            // Le plus long d'abord : « mon e-mail pro » avant « mon e-mail ».
            .sorted { $0.trigger.count > $1.trigger.count }
        guard !usable.isEmpty else { return text }

        // Dictée réduite à un seul déclencheur : le texte du snippet, tel quel, sans ponctuation ajoutée.
        let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,!?…:;\"'«»“”\n"))
        if let whole = usable.first(where: { $0.trigger.compare(bare, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return whole.expansion
        }

        var result = text
        for snippet in usable {
            guard let regex = regex(for: snippet.trigger) else { continue }
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result, range: range, withTemplate: NSRegularExpression.escapedTemplate(for: snippet.expansion)
            )
        }
        return result
    }

    /// Le déclencheur en mots entiers, insensible à la casse, guillemets éventuels compris,
    /// espaces multiples tolérés.
    private static func regex(for trigger: String) -> NSRegularExpression? {
        let words = trigger.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
        let body = words.joined(separator: #"\s+"#)
        let pattern = #"(?:[«“"]\s*)?(?<![\p{L}\p{N}])"# + body + #"(?![\p{L}\p{N}])(?:\s*[»”"])?"#
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }
}
