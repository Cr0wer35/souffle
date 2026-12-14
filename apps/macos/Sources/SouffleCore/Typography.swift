import Foundation

/// Règles déterministes appliquées après Claude : raccord avec le texte déjà présent avant le curseur.
public enum Typography {
    /// L'apostrophe française : celle du clavier, entre deux lettres, devient ’ (« d'une » → « d’une »).
    public static func apostrophes(_ text: String) -> String {
        guard text.contains("'") else { return text }
        var characters = Array(text)
        for index in characters.indices.dropFirst().dropLast() where characters[index] == "'" {
            if characters[index - 1].isLetter, characters[index + 1].isLetter || characters[index + 1].isNumber { characters[index] = "’" }
        }
        return String(characters)
    }

    /// L'apostrophe, et l'espace insécable devant « : ; ? ! » et dans les guillemets quand Claude en a mis une simple.
    /// Seulement si elle y est : une heure (« 12:04 ») ou une adresse ne changent pas.
    public static func french(_ text: String) -> String {
        var text = apostrophes(text)
        for mark in [":", ";", "?", "!", "»"] { text = text.replacingOccurrences(of: " \(mark)", with: "\u{00A0}\(mark)") }
        return text.replacingOccurrences(of: "«\u{20}", with: "«\u{00A0}")
    }

    public static func fit(_ text: String, after textBefore: String) -> String {
        guard let previous = textBefore.last, !text.isEmpty else { return text }
        var result = text

        // Milieu de phrase : pas de majuscule initiale (sauf un sigle ou un nom propre, qu'on ne sait pas distinguer ici).
        // On juge sur le dernier caractère visible : « Ok. » suivi d'une espace termine bien une phrase.
        let lastVisible = textBefore.last { !$0.isWhitespace }
        let sentenceEnded = previous.isNewline || isListMark(textBefore) || lastVisible.map { ".!?".contains($0) } ?? true
        if !sentenceEnded, let first = result.first, first.isUppercase, !(result.dropFirst().first?.isUppercase ?? false) {
            result = first.lowercased() + result.dropFirst()
        }

        // Une espace entre le texte existant et le texte dicté, sauf après une espace, un saut de ligne ou une ouverture.
        let needsSpace = !(previous.isWhitespace || "([{«\"'’".contains(previous))
        if needsSpace, let first = result.first, !first.isNewline, !".,;:!?)]}»".contains(first) {
            result = " " + result
        }
        return result
    }

    /// Le curseur est au début d'une ligne de liste (« • », « - », « ☐ ») : ce qui vient est une phrase neuve.
    private static func isListMark(_ textBefore: String) -> Bool {
        let line = textBefore.split(whereSeparator: \.isNewline).last ?? ""
        return ["•", "-", "*", "☐", "☑", "№"].contains(line.trimmingCharacters(in: .whitespaces))
    }
}
