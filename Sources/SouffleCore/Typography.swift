import Foundation

/// Règles déterministes appliquées après Claude : raccord avec le texte déjà présent avant le curseur.
public enum Typography {
    public static func fit(_ text: String, after textBefore: String) -> String {
        guard let previous = textBefore.last, !text.isEmpty else { return text }
        var result = text

        // Milieu de phrase : pas de majuscule initiale (sauf un sigle ou un nom propre, qu'on ne sait pas distinguer ici).
        // On juge sur le dernier caractère visible : « Ok. » suivi d'une espace termine bien une phrase.
        let lastVisible = textBefore.last { !$0.isWhitespace }
        let sentenceEnded = previous.isNewline || lastVisible.map { ".!?".contains($0) } ?? true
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
}
