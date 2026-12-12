import SouffleCore

/// La saisie de l'utilisateur, traduite en requête FTS5 sans jamais être lue comme syntaxe.
enum FullTextQuery {
    /// Une seule phrase entre guillemets, préfixe sur le dernier mot : « ecrire a clai » trouve « Écrire à Claire ».
    /// Seuls des mots (lettres et chiffres) entrent dans la phrase : guillemets, `*`, `-`, `NOT` ou `:` n'y sont que du
    /// texte. `nil` quand la saisie ne contient aucun mot.
    static func phrase(_ input: String) -> String? {
        let words = SearchText.words(input)
        guard !words.isEmpty else { return nil }
        return "\"" + words.joined(separator: " ") + "\"*"
    }
}
