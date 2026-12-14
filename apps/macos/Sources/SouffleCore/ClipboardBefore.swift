/// Ce que le presse-papier contenait avant les collages de Souffle. Deux collages rapprochés (les lignes d'un texte
/// sélectionné, deux dictées de suite) : le second trouve le texte du premier, pas encore rendu ; c'est toujours le
/// contenu de la personne qu'il faut garder, jamais un texte de Souffle.
public struct ClipboardBefore<Contents> {
    private var kept: (contents: Contents, changeCount: Int)?

    public init() {}

    /// À appeler avant d'écrire : `changeCount` est celui du presse-papier à cet instant.
    public func contents(at changeCount: Int, read: () -> Contents) -> Contents {
        if let kept, kept.changeCount == changeCount { return kept.contents }
        return read()
    }

    /// Souffle vient d'écrire : `changeCount` est celui d'après.
    public mutating func wrote(over contents: Contents, changeCount: Int) { kept = (contents, changeCount) }

    /// Le contenu d'avant est revenu, ou n'a plus à revenir.
    public mutating func forget() { kept = nil }
}
