import Foundation

/// Mode « Automatique » : ce qui se corrige seul, sans geste. Prudent pour commencer (lead, 2026-12-12) : seulement
/// les accents et une typographie limitée (apostrophe typographique, espaces insécables, majuscule en début de
/// phrase), dans les phrases finies avant le curseur. La catégorie du modèle ne décide jamais seule : la forme du
/// changement doit la confirmer. Un accord, une virgule ajoutée, un accent qui fait d'un mot un autre restent
/// soulignés.
public enum CorrectionAutomatic {
    public struct Split: Equatable, Sendable {
        /// Les seuls changements sûrs : du paragraphe tapé au paragraphe partiellement corrigé.
        public let alone: LiveCorrectionMachine.Suggestion
        /// Le reste, souligné après le collage : du paragraphe partiel au paragraphe corrigé ; nil s'il ne reste rien.
        public let rest: LiveCorrectionMachine.Suggestion?
    }

    static let sureCategories: Set<String> = ["accent", "typographie"]
    static let sentenceEnds: Set<Character> = [".", "!", "?", "…"]
    /// Des mots qu'un accent change en un autre mot : jamais corrigés seuls (comparés sans accents, en minuscules).
    static let homographs: Set<String> = ["a", "ou", "la", "du", "sur", "des", "mur", "mure", "cote", "cotes", "tache",
                                          "taches", "jeune", "jeunes", "mais", "pecher", "peche", "cru", "crue",
                                          "foret", "forets", "pate", "pates", "pres", "ma"]

    /// nil si rien n'est sûr : la suggestion entière est alors soulignée, comme en « Discrète ».
    /// `neverAlone` : les mots que cette app ne veut plus voir corrigés seuls (après un ⌘Z).
    public static func split(_ suggestion: LiveCorrectionMachine.Suggestion, neverAlone: [String]) -> Split? {
        let block = suggestion.block
        guard let end = finishedEnd(block.text, before: suggestion.cursorUTF16 - block.utf16Range.lowerBound) else {
            return nil
        }
        let never = Set(neverAlone.map { $0.lowercased() })
        let sure = suggestion.diff.changes.filter {
            $0.utf16Range.upperBound <= end && isSure($0, in: block, described: suggestion.described, never: never)
        }
        guard !sure.isEmpty else { return nil }
        let partial = CorrectionFilter.rebuild(block.text, keeping: sure)
        let aloneDiff = CorrectionDiff(original: block.text, corrected: partial)
        let alone = LiveCorrectionMachine.Suggestion(token: suggestion.token, block: block, corrected: partial,
                                                     diff: aloneDiff, cursorUTF16: suggestion.cursorUTF16,
                                                     described: suggestion.described, holdsLastWord: suggestion.holdsLastWord)
        let restDiff = CorrectionDiff(original: partial, corrected: suggestion.corrected)
        guard !restDiff.isEmpty else { return Split(alone: alone, rest: nil) }
        let start = block.utf16Range.lowerBound
        let cursor = aloneDiff.covering.map { LiveCorrectionMachine.cursor(suggestion.cursorUTF16, after: $0.shifted(by: start)) }
        let rest = LiveCorrectionMachine.Suggestion(
            token: suggestion.token, block: TextBlock(text: partial, utf16Range: start..<(start + partial.utf16.count)),
            corrected: suggestion.corrected, diff: restDiff, cursorUTF16: cursor ?? suggestion.cursorUTF16,
            described: suggestion.described, holdsLastWord: suggestion.holdsLastWord)
        return Split(alone: alone, rest: rest)
    }

    /// Les mots tapés que ⌘Z retire de la correction automatique dans cette app : ceux que `split` vérifie.
    public static func undoneWords(_ alone: LiveCorrectionMachine.Suggestion) -> [String] {
        alone.diff.changes.flatMap { words(of: $0, in: alone.block) }
    }

    /// La fin (UTF-16, ponctuation comprise) de la dernière phrase finie avant le curseur ; nil s'il n'y en a pas.
    /// Une ponctuation finale ne finit la phrase que suivie d'un espace, ou juste avant le curseur : « 3.5 » et
    /// « exemple.com » ne finissent rien.
    static func finishedEnd(_ text: String, before cursor: Int) -> Int? {
        let characters = Array(text)
        var end: Int?
        var offset = 0
        for (index, character) in characters.enumerated() {
            let length = character.utf16.count
            guard offset + length <= cursor else { break }
            offset += length
            guard sentenceEnds.contains(character) else { continue }
            if offset == cursor || index + 1 == characters.count || characters[index + 1].isWhitespace { end = offset }
        }
        return end
    }

    private static func isSure(_ change: TextEdit, in block: TextBlock, described: [CorrectionReply.Change],
                               never: Set<String>) -> Bool {
        guard let category = category(of: change, in: block, described: described),
              sureCategories.contains(category) else { return false }
        if words(of: change, in: block).contains(where: { never.contains($0.lowercased()) }) { return false }
        let typed = (block.text as NSString).substring(with: NSRange(change.utf16Range))
        for (old, new) in zip(words(typed), words(change.replacement)) where old != new && changesMeaning(old, new) {
            return false
        }
        let changed = CorrectionFilter.rebuild(block.text, keeping: [change])
        return sameButTypography(capitalizingSentenceStart(block.text, at: change.utf16Range), changed)
    }

    /// Les mots d'un changement : ceux qu'il touche ; pour un ajout ou un échange d'espaces, le mot qui le précède
    /// (à défaut, celui qui le suit).
    private static func words(of change: TextEdit, in block: TextBlock) -> [String] {
        let text = block.text as NSString
        let touched = words(text.substring(with: NSRange(change.utf16Range)))
        guard touched.isEmpty else { return touched }
        let tokens = Token.split(block.text).filter(\.isWord)
        let neighbour = tokens.last { $0.range.upperBound <= change.utf16Range.lowerBound }
            ?? tokens.first { $0.range.lowerBound >= change.utf16Range.upperBound }
        return neighbour.map { [String($0.text)] } ?? []
    }

    /// La catégorie que le modèle donne au changement. Un échange d'espaces (« Bonjour ! » → « Bonjour !» insécable)
    /// n'a pas de mot à lui : on le lit avec ses voisins.
    private static func category(of change: TextEdit, in block: TextBlock, described: [CorrectionReply.Change]) -> String? {
        if let category = CorrectionSpan.span(for: change, in: block, described: described)?.category { return category }
        let tokens = Token.split(block.text)
        guard let before = tokens.last(where: { $0.range.upperBound <= change.utf16Range.lowerBound }),
              let after = tokens.first(where: { $0.range.lowerBound >= change.utf16Range.upperBound }) else { return nil }
        let text = block.text as NSString
        let lead = text.substring(with: NSRange(before.range))
        let trail = text.substring(with: NSRange(after.range))
        let typed = text.substring(with: NSRange(change.utf16Range))
        return CorrectionSpan.category(from: lead + typed + trail, to: lead + change.replacement + trail, in: described)
    }

    /// Un accent qui fait d'un mot un autre mot (« a » → « à », « mange » → « mangé »), ou qui en déplace un déjà là.
    private static func changesMeaning(_ old: String, _ new: String) -> Bool {
        let folded = old.folding(options: .diacriticInsensitive, locale: nil).lowercased()
        if old != folded.applyingCase(of: old) { return true }
        if homographs.contains(folded) { return true }
        let ending = new.lowercased()
        return (old.lowercased().hasSuffix("e") || old.lowercased().hasSuffix("es"))
            && (ending.hasSuffix("é") || ending.hasSuffix("és"))
    }

    /// Le texte corrigé ne diffère du texte tapé que par les accents, l'apostrophe typographique et des espaces
    /// insécables devant ; : ! ? » ou après « (posés ou mis à la place d'un espace, jamais retirés). Retirer un
    /// espace ou en ajouter un sécable n'est pas sûr.
    static func sameButTypography(_ typed: String, _ corrected: String) -> Bool {
        let spaceAnyKind = "[ \u{00A0}\u{202F}]"
        let nonBreaking = "[\u{00A0}\u{202F}]"
        let typedSkeleton = skeleton(typed, removingSpaces: spaceAnyKind)
        let correctedSkeleton = skeleton(corrected, removingSpaces: nonBreaking)
        return typedSkeleton == correctedSkeleton
            && typographicSpaces(in: corrected, of: nonBreaking) >= typographicSpaces(in: typed, of: spaceAnyKind)
    }

    private static func skeleton(_ text: String, removingSpaces space: String) -> String {
        text.folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: typographicSpace(space), with: "", options: .regularExpression)
    }

    /// Un espace devant ; : ! ? », ou après «.
    private static func typographicSpace(_ space: String) -> String {
        "\(space)(?=[;:!?»])|(?<=«)\(space)"
    }

    private static func typographicSpaces(in text: String, of space: String) -> Int {
        let regex = try? NSRegularExpression(pattern: typographicSpace(space))
        return regex?.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) ?? 0
    }

    /// Le texte avec une majuscule au premier mot du changement, s'il commence une phrase.
    static func capitalizingSentenceStart(_ text: String, at range: Range<Int>) -> String {
        let string = text as NSString
        let typed = string.substring(with: NSRange(range))
        guard let first = typed.first, first.isLetter, first.isLowercase,
              startsSentence(string.substring(to: range.lowerBound)) else { return text }
        return string.replacingCharacters(in: NSRange(location: range.lowerBound, length: first.utf16.count),
                                          with: first.uppercased())
    }

    static func startsSentence(_ before: String) -> Bool {
        guard let last = before.last(where: { !$0.isWhitespace && !"«\"“(".contains($0) }) else { return true }
        return sentenceEnds.contains(last)
    }

    private static func words(_ text: String) -> [String] {
        Token.split(text).filter(\.isWord).map { String($0.text) }
    }
}

private extension String {
    /// Ce texte (sans accents, en minuscules) avec la casse de `model`, lettre à lettre.
    func applyingCase(of model: String) -> String {
        String(zip(self, model).map { $1.isUppercase ? Character($0.uppercased()) : $0 })
    }
}
