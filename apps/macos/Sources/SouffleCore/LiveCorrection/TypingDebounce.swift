/// Décide, à chaque lecture du champ, si assez de texte nouveau a été tapé pour demander une correction.
/// Les mots sont comptés par rapport à la dernière lecture du même paragraphe du même champ.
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
    private var nextReadIsBaseline = false

    init(minNewWords: Int) {
        self.minNewWords = minNewWords
    }

    /// La prochaine lecture sert seulement de point de départ : le texte dicté n'est jamais compté comme tapé (une
    /// dictée seule ne déclenche pas de requête ; le paragraphe entier part si l'on y tape ensuite).
    mutating func takeNextReadAsBaseline() {
        nextReadIsBaseline = true
    }

    /// Au moins `minNewWords` mots nouveaux, ou une phrase terminée juste avant le curseur après au moins un mot.
    /// Un paragraphe jamais lu compte depuis zéro. Quand la réponse est oui, le paragraphe devient le point de départ.
    mutating func shouldRequest(_ block: TextBlock, in field: FieldSnapshot) -> Bool {
        let key = FieldKey(bundleID: field.bundleID, fieldID: field.fieldID)
        let current = Baseline(blockStart: block.utf16Range.lowerBound, words: block.wordCount)
        if nextReadIsBaseline {
            nextReadIsBaseline = false
            remember(current, for: key)
            return false
        }
        let previous = baselines[key].flatMap { $0.blockStart == current.blockStart ? $0.words : nil } ?? 0
        let newWords = current.words - previous
        if newWords < 0 {
            remember(current, for: key) // des mots effacés : on repart d'ici
            return false
        }
        let ready = newWords >= minNewWords || (newWords >= 1 && field.endsSentenceBeforeCursor)
        if ready { remember(current, for: key) }
        return ready
    }

    private mutating func remember(_ baseline: Baseline, for key: FieldKey) {
        if baselines.count >= Self.maxFields, baselines[key] == nil { baselines.removeAll() }
        baselines[key] = baseline
    }
}
