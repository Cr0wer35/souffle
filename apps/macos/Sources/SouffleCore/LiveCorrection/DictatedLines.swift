import Foundation

/// Les lignes dictées où l'on n'a rien tapé : elles ne partent jamais à la correction. Une ligne dictée part en entier
/// dès que l'on y tape.
/// En mémoire seulement. Limites : trois lignes dictées réunies en une partent ; si la première lecture après la dictée
/// s'est faite dans un autre champ, ou loin de la ligne, une touche tapée puis effacée dans une ligne dictée la fait
/// partir.
struct DictatedLines: Sendable {
    private static let maxFields = 32
    private var lines: [FieldSnapshot.Key: [String]] = [:]
    private var nextReadIsDictated = false

    /// Une dictée vient de finir : la prochaine lecture montre ses lignes telles quelles.
    mutating func dictationEnded() {
        nextReadIsDictated = true
    }

    /// À chaque lecture. Vrai si c'est la première après une dictée : rien n'est à demander.
    mutating func takeFirstRead(of field: FieldSnapshot) -> Bool {
        guard nextReadIsDictated else { return false }
        nextReadIsDictated = false
        if lines.count >= Self.maxFields { lines.removeAll() }
        lines[field.key] = field.text.split(whereSeparator: \.isNewline).map(String.init)
        return true
    }

    /// Une ligne dictée telle quelle, ou dont on n'a fait que retirer : coupée par un Retour, mots ou lettres effacés,
    /// espace au bout, réunie à la suivante par un retour arrière. Aucun mot n'y a été tapé.
    func contains(_ block: TextBlock, in field: FieldSnapshot) -> Bool {
        let text = block.text.trimmingCharacters(in: .whitespaces)
        guard let lines = lines[field.key] else { return false }
        let joined = zip(lines, lines.dropFirst()).flatMap { [$0 + $1, $0 + " " + $1] }
        return (lines + joined).contains { $0.contains(text) || Self.isErasure(text, of: $0) }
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
