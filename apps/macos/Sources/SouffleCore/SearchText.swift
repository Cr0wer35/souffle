/// Découpage d'une saisie de recherche en mots, partagé par l'index plein texte et les listes en mémoire.
public enum SearchText {
    /// Mots normalisés (minuscules, sans accents) : suites de lettres et de chiffres, tout le reste sépare.
    /// Même règle que le tokenizer `unicode61` de l'index : « c’est-à-dire » donne `c`, `est`, `a`, `dire`.
    public static func words(_ text: String) -> [String] {
        MeetingSearch.normalized(text)
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
    }
}
