import Foundation

/// Ce qui change dans le texte sélectionné : de quoi le montrer, puis le coller ligne par ligne.
public struct SelectionCorrection: Equatable, Sendable {
    struct LineChange: Equatable, Sendable {
        let block: TextBlock
        let diff: CorrectionDiff
    }

    /// Un collage : une ligne, à sa place dans le champ au moment où son tour vient.
    public struct Step: Equatable, Sendable {
        public let edit: TextEdit
        public let expected: TextBlock
        public let cursorAfter: Int
    }

    /// Le texte sélectionné, tel qu'il était.
    public let text: String
    /// Les changements, plages dans `text`.
    public let changes: [TextEdit]
    /// Le texte sélectionné, corrigé, avec ses propres sauts de ligne.
    public let corrected: String
    /// La dernière ligne d'abord : ce qui est au-dessus ne bouge pas. Vide si l'app ne dit pas où est la sélection.
    public let steps: [Step]

    init(text: String, start: Int?, lines: [LineChange]) {
        self.text = text
        changes = lines.flatMap { line in line.diff.changes.map { $0.shifted(by: line.block.utf16Range.lowerBound) } }
        corrected = CorrectionFilter.rebuild(text, keeping: changes)
        guard let start else { steps = []; return }
        let end = start + corrected.utf16.count
        steps = lines.enumerated().reversed().compactMap { index, line in
            guard let covering = line.diff.covering else { return nil }
            let block = line.block.shifted(by: start)
            let edit = covering.shifted(by: block.utf16Range.lowerBound)
            return Step(edit: edit, expected: block, cursorAfter: index == 0 ? end : edit.utf16Range.lowerBound)
        }
    }

    /// Ce que montre la carte : le texte entier s'il est court, sinon ce qui entoure chaque changement.
    public struct Excerpt: Equatable, Sendable {
        public let text: String
        /// Plages dans `text`.
        public let changes: [TextEdit]
        public let isPartial: Bool
    }

    private static let wholeUpTo = 360
    private static let maxExcerpt = 420
    private static let around = 36

    public var excerpt: Excerpt {
        guard text.count + changes.reduce(0, { $0 + $1.replacement.count }) > Self.wholeUpTo else {
            return Excerpt(text: text, changes: changes, isPartial: false)
        }
        let source = text as NSString
        var shown = "", kept: [TextEdit] = [], end = 0
        for change in changes {
            let window = Self.window(around: change.utf16Range, in: source)
            if !kept.isEmpty, shown.count + change.replacement.count > Self.maxExcerpt { break }
            let from = max(window.lowerBound, end)
            if from > end || kept.isEmpty { shown += Self.gap(from: end, to: from, in: source, isFirst: kept.isEmpty) }
            let shift = shown.utf16.count - from
            shown += source.substring(with: NSRange(from..<max(window.upperBound, from)))
            kept.append(change.shifted(by: shift))
            end = max(window.upperBound, end)
        }
        if end < source.length { shown += " …" }
        return Excerpt(text: shown, changes: kept, isPartial: true)
    }

    /// Le changement et quelques mots de sa ligne de part et d'autre, sans en couper un.
    private static func window(around change: Range<Int>, in text: NSString) -> Range<Int> {
        let line = text.lineRange(for: NSRange(change))
        var lower = max(line.location, change.lowerBound - around), upper = min(NSMaxRange(line), change.upperBound + around)
        if lower > line.location {
            let space = text.rangeOfCharacter(from: .whitespaces, range: NSRange(lower..<change.lowerBound))
            lower = space.location == NSNotFound ? change.lowerBound : NSMaxRange(space)
        }
        if upper < NSMaxRange(line) {
            let space = text.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(change.upperBound..<upper))
            upper = space.location == NSNotFound ? change.upperBound : space.location
        }
        while upper > change.upperBound, CharacterSet.newlines.contains(Unicode.Scalar(text.character(at: upper - 1)) ?? "x") { upper -= 1 }
        return lower..<upper
    }

    /// Ce qui est sauté : « … » à la place des mots, un saut de ligne d'une ligne à l'autre.
    private static func gap(from end: Int, to next: Int, in text: NSString, isFirst: Bool) -> String {
        if isFirst { return next > 0 ? "… " : "" }
        let skipped = text.substring(with: NSRange(end..<next))
        let lines = skipped.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard lines.count > 1, let before = lines.first, let after = lines.last else {
            return skipped.allSatisfy(\.isWhitespace) ? skipped : " … "
        }
        return (before.allSatisfy(\.isWhitespace) ? "" : " …") + "\n" + (after.allSatisfy(\.isWhitespace) ? "" : "… ")
    }
}
