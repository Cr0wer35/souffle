/// Une entrée d'une petite liste cherchée en mémoire par la palette : onglet, réglage, mot du dictionnaire, raccourci.
public struct StaticSearchEntry<ID: Hashable & Sendable>: Equatable, Sendable {
    public let id: ID
    /// Ce que la palette affiche.
    public let title: String
    /// D'autres mots qui doivent la trouver (« essai », « abonnement » pour « Réglages Compte »).
    public let keywords: [String]

    public init(id: ID, title: String, keywords: [String] = []) {
        self.id = id
        self.title = title
        self.keywords = keywords
    }
}

/// La recherche dans les listes en mémoire, avec la même lecture de la saisie que l'index (`SearchText.words`).
public enum StaticSearch {
    /// Entrées dont chaque mot saisi commence un mot du titre ou des mots-clés, dans n'importe quel ordre, sans casse ni
    /// accents. D'abord celles que leur titre suffit à trouver, puis les autres ; l'ordre de la liste à l'intérieur.
    /// Saisie vide ou sans aucun mot : aucune entrée.
    public static func matches<ID>(_ query: String, in entries: [StaticSearchEntry<ID>]) -> [StaticSearchEntry<ID>] {
        let needles = SearchText.words(query)
        guard !needles.isEmpty else { return [] }
        var byTitle: [StaticSearchEntry<ID>] = []
        var byKeywords: [StaticSearchEntry<ID>] = []
        for entry in entries {
            let titleWords = SearchText.words(entry.title)
            if covers(needles, titleWords) {
                byTitle.append(entry)
            } else if covers(needles, titleWords + entry.keywords.flatMap(SearchText.words)) {
                byKeywords.append(entry)
            }
        }
        return byTitle + byKeywords
    }

    private static func covers(_ needles: [String], _ words: [String]) -> Bool {
        needles.allSatisfy { needle in words.contains { $0.hasPrefix(needle) } }
    }
}
