import SouffleCore

/// La saisie de l'utilisateur, traduite en requête FTS5 sans jamais être lue comme syntaxe.
enum FullTextQuery {
    /// Chaque mot saisi, en début de mot, dans n'importe quel ordre : « mars budg » trouve « Le budget de mars ».
    /// Une règle pour toute recherche de Souffle. Chaque mot est une phrase entre guillemets suivie de `*` ; FTS5 lit des
    /// phrases côte à côte comme un ET. Seuls des mots (lettres et chiffres) y entrent : guillemets, `*`, `-`, `NOT`
    /// ou `:` n'y sont que du texte. `nil` quand la saisie ne contient aucun mot.
    static func match(_ input: String) -> String? {
        let words = SearchText.words(input)
        guard !words.isEmpty else { return nil }
        return words.map { "\"\($0)\"*" }.joined(separator: " ")
    }
}
