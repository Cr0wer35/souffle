import Foundation

/// Les lignes que Souffle vient d'écrire lui-même : elles ne partent jamais à la correction. Une ligne dictée part en
/// entier dès que l'on y tape.
/// Reconnues au texte collé, jamais à ce que montre la lecture d'après : on dicte dans une app, puis on tape dans une autre.
/// En mémoire seulement. Limite : trois lignes dictées réunies en une partent.
struct DictatedLines: Sendable {
    private static let maxDictations = 32
    private var dictations: [[String]] = []

    mutating func remember(_ text: String) {
        let lines = text.split(whereSeparator: \.isNewline).map { Self.plain(String($0)) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }
        if dictations.count >= Self.maxDictations { dictations.removeFirst() }
        dictations.append(lines)
    }

    /// Une ligne dictée telle quelle, ou dont on n'a fait que retirer : coupée par un Retour, mots ou lettres effacés,
    /// espace au bout, réunie à la suivante par un retour arrière. Aucun mot n'y a été tapé.
    func contains(_ block: TextBlock) -> Bool {
        let text = Self.plain(block.text)
        return dictations.contains { lines in
            let joined = zip(lines, lines.dropFirst()).flatMap { [$0 + $1, $0 + " " + $1] }
            return (lines + joined).contains { $0.contains(text) || Self.isErasure(text, of: $0) }
        }
    }

    /// Les apps changent parfois les espaces et les apostrophes de ce qu'on y colle.
    private static func plain(_ text: String) -> String {
        String(text.map { character in
            switch character {
            case "\u{00A0}", "\u{202F}", "\u{2009}": " "
            case "’", "‘": "'"
            default: character
            }
        }).trimmingCharacters(in: .whitespaces)
    }

    /// `text` s'obtient en effaçant des lettres de `line`. Presque toute ligne courte s'obtient ainsi d'une longue : il
    /// doit en rester au moins un quart.
    private static func isErasure(_ text: String, of line: String) -> Bool {
        guard text.count * 4 >= line.count else { return false }
        var rest = text[...]
        for character in line where character == rest.first { rest.removeFirst() }
        return rest.isEmpty
    }
}
