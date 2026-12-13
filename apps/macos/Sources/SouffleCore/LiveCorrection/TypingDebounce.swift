/// Décide, à chaque lecture du champ, si assez de texte nouveau a été tapé pour demander une correction.
/// Les mots sont comptés par rapport à la dernière lecture de la même ligne du même champ.
struct TypingDebounce: Sendable {
    private struct FieldKey: Hashable {
        let bundleID: String?
        let fieldID: Int?
    }

    private struct Baseline {
        let blockStart: Int
        let words: Int
    }

    private static let maxFields = 32
    private let minNewWords: Int
    private var baselines: [FieldKey: Baseline] = [:]
    private var lastRequested: FieldKey?
    private var nextReadIsBaseline = false
    /// Les lignes du champ à la première lecture après une dictée : telles quelles, elles ne sont pas demandées. En
    /// mémoire seulement. Limite : si cette lecture s'est faite dans un autre champ, ou loin de la ligne, une touche
    /// tapée puis effacée dans une ligne dictée la fait partir.
    private var untypedLines: [FieldKey: [String]] = [:]

    init(minNewWords: Int) {
        self.minNewWords = minNewWords
    }

    /// La prochaine lecture sert seulement de point de départ : le texte dicté n'est jamais compté comme tapé (une
    /// dictée seule ne déclenche pas de requête ; une ligne dictée part en entier si l'on y tape ensuite).
    mutating func takeNextReadAsBaseline() {
        nextReadIsBaseline = true
    }

    /// La correction de la dernière ligne demandée n'a été ni vue jusqu'au bout ni refusée : elle compte de nouveau
    /// depuis zéro, une seule frappe suffira.
    mutating func forgetLastRequest() {
        if let lastRequested { baselines[lastRequested] = nil }
        lastRequested = nil
    }

    /// Au moins `minNewWords` mots nouveaux, ou une phrase terminée juste avant le curseur après au moins un mot.
    /// Une ligne jamais lue compte depuis zéro. Quand la réponse est oui, la ligne devient le point de départ.
    /// `block` nil (ligne vide, trop courte) : rien à demander, mais la lecture sert quand même de point de départ.
    mutating func shouldRequest(_ block: TextBlock?, in field: FieldSnapshot) -> Bool {
        let key = FieldKey(bundleID: field.bundleID, fieldID: field.fieldID)
        if nextReadIsBaseline {
            nextReadIsBaseline = false
            if untypedLines.count >= Self.maxFields { untypedLines.removeAll() }
            untypedLines[key] = field.text.split(whereSeparator: \.isNewline).map(String.init)
            if let block { remember(Baseline(blockStart: block.utf16Range.lowerBound, words: block.wordCount), for: key) }
            return false
        }
        guard let block, !isUntyped(block, in: key) else { return false }
        let current = Baseline(blockStart: block.utf16Range.lowerBound, words: block.wordCount)
        let previous = baselines[key].flatMap { $0.blockStart == current.blockStart ? $0.words : nil } ?? 0
        let newWords = current.words - previous
        if newWords < 0 {
            remember(current, for: key) // des mots effacés : on repart d'ici
            return false
        }
        let ready = newWords >= minNewWords || (newWords >= 1 && field.endsSentenceBeforeCursor)
        if ready {
            remember(current, for: key)
            lastRequested = key
        }
        return ready
    }

    /// Une ligne dictée, ou un morceau (coupée par un Retour, mots effacés au bord) : aucun mot n'y a été tapé.
    private func isUntyped(_ block: TextBlock, in key: FieldKey) -> Bool {
        untypedLines[key]?.contains { $0.contains(block.text) } ?? false
    }

    private mutating func remember(_ baseline: Baseline, for key: FieldKey) {
        if baselines.count >= Self.maxFields, baselines[key] == nil { baselines.removeAll() }
        baselines[key] = baseline
    }
}
