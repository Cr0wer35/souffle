/// Les lignes dictées où l'on n'a rien tapé : elles ne partent jamais à la correction. Une ligne dictée part en entier
/// dès que l'on y tape.
/// En mémoire seulement. Limite : si la première lecture après la dictée s'est faite dans un autre champ, ou loin de la
/// ligne, une touche tapée puis effacée dans une ligne dictée la fait partir.
struct DictatedLines: Sendable {
    private struct FieldKey: Hashable {
        let bundleID: String?
        let fieldID: Int?

        init(_ field: FieldSnapshot) {
            bundleID = field.bundleID
            fieldID = field.fieldID
        }
    }

    private static let maxFields = 32
    private var lines: [FieldKey: [String]] = [:]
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
        lines[FieldKey(field)] = field.text.split(whereSeparator: \.isNewline).map(String.init)
        return true
    }

    /// Une ligne dictée, ou un morceau (coupée par un Retour, mots effacés au bord) : aucun mot n'y a été tapé.
    func contains(_ block: TextBlock, in field: FieldSnapshot) -> Bool {
        lines[FieldKey(field)]?.contains { $0.contains(block.text) } ?? false
    }
}
