import CoreGraphics
import Foundation

/// Un mot (ou groupe de mots) à corriger, tel que le mode « Discrète » le souligne : sa plage tapée, absolue dans le
/// champ, ce qui le remplace, et la catégorie donnée par le modèle (« conjugaison »…), nil si aucune ne correspond.
public struct CorrectionSpan: Equatable, Sendable {
    public let range: Range<Int>
    public let from: String
    public let to: String
    public let category: String?

    public init(range: Range<Int>, from: String, to: String, category: String?) {
        self.range = range
        self.from = from
        self.to = to
        self.category = category
    }

    /// Un span par changement du paragraphe. Un ajout pur (une virgule, un mot oublié) n'a pas de texte tapé à
    /// souligner : il est montré sur le mot qui le précède ; sans mot avant lui, il n'est pas souligné.
    public static func spans(of suggestion: LiveCorrectionMachine.Suggestion) -> [CorrectionSpan] {
        suggestion.diff.changes.compactMap {
            span(for: $0, in: suggestion.block, described: suggestion.described)
        }
    }

    /// Le span d'un changement du paragraphe ; nil pour un ajout sans mot avant lui.
    static func span(for change: TextEdit, in block: TextBlock, described: [CorrectionReply.Change]) -> CorrectionSpan? {
        let typed = block.text as NSString
        let start = block.utf16Range.lowerBound
        var range = change.utf16Range
        var from = typed.substring(with: NSRange(range))
        var to = change.replacement
        if range.isEmpty {
            guard let word = wordBefore(range.lowerBound, in: typed) else { return nil }
            let lead = typed.substring(with: NSRange(word.lowerBound..<range.lowerBound))
            range = word
            from = lead
            to = lead + to
        }
        from = from.trimmingCharacters(in: .whitespacesAndNewlines)
        to = to.trimmingCharacters(in: .whitespacesAndNewlines)
        return CorrectionSpan(range: (range.lowerBound + start)..<(range.upperBound + start), from: from, to: to,
                              category: category(from: from, to: to, in: described))
    }

    /// Le span sous la souris, avec un peu de marge autour du soulignement. `rects` : un rectangle par span, nil si
    /// l'accessibilité n'a pas su le placer (rien n'est alors dessiné ni survolable).
    public static func index(at point: CGPoint, in rects: [CGRect?]) -> Int? {
        rects.firstIndex { $0?.insetBy(dx: -2, dy: -4).contains(point) ?? false }
    }

    /// Où souligner un span, d'après les rectangles que l'accessibilité donne pour lui et pour son premier caractère.
    /// nil plutôt qu'un soulignement mal placé : rectangle absent ou vide, span sur deux lignes (plus haut que son
    /// premier caractère), ou premier caractère hors du span.
    public static func underlineRect(span: CGRect?, firstCharacter: CGRect?) -> CGRect? {
        guard let span, let firstCharacter, span.width > 0, span.height > 0, firstCharacter.height > 0,
              span.height <= firstCharacter.height * 1.5,
              span.insetBy(dx: -1, dy: -1).contains(CGPoint(x: firstCharacter.minX, y: firstCharacter.midY)) else {
            return nil
        }
        return span
    }

    /// Rectangle d'accessibilité (origine en haut à gauche de l'écran principal) en rectangle d'écran AppKit (origine
    /// en bas à gauche).
    public static func screenRect(fromAccessibility rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Le mot qui finit juste avant `offset` (espaces ignorés).
    private static func wordBefore(_ offset: Int, in text: NSString) -> Range<Int>? {
        var end = offset
        while end > 0, isSpace(text.character(at: end - 1)) { end -= 1 }
        var begin = end
        while begin > 0, !isSpace(text.character(at: begin - 1)) { begin -= 1 }
        return begin < end ? begin..<end : nil
    }

    private static func isSpace(_ unit: unichar) -> Bool {
        Unicode.Scalar(unit).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
    }

    /// Le changement décrit par le modèle avec les mêmes mots, sinon celui qui les contient (le modèle décrit parfois
    /// un groupe plus large que le diff mot à mot).
    private static func category(from: String, to: String, in described: [CorrectionReply.Change]) -> String? {
        let exact = described.first { $0.from == from && $0.to == to }
        let wider = described.first { containsWords($0.from, from) && containsWords($0.to, to) }
        return (exact ?? wider)?.category
    }

    /// `part` se retrouve dans `whole` mot pour mot : « a » n'est pas dans « la ».
    static func containsWords(_ whole: String, _ part: String) -> Bool {
        let wholeTokens = Token.split(whole).map(\.text)
        let partTokens = Token.split(part).map(\.text)
        guard !partTokens.isEmpty, partTokens.count <= wholeTokens.count else { return false }
        return (0...(wholeTokens.count - partTokens.count)).contains { start in
            wholeTokens[start..<(start + partTokens.count)].elementsEqual(partTokens)
        }
    }
}
