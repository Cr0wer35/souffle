import Foundation

/// La ligne où se trouve le curseur, d'un retour à la ligne à l'autre : ce qui part à la correction, et où
/// l'acceptation remplace. Jamais plus d'une ligne : un collage par-dessus un saut de ligne change le style de la ligne
/// suivante (Notes, essai du 2026-12-13) ou réunit les deux (2026-12-12).
public struct TextBlock: Equatable, Sendable {
    public let text: String
    /// Plage UTF-16 absolue dans le champ.
    public let utf16Range: Range<Int>

    public init(text: String, utf16Range: Range<Int>) {
        self.text = text
        self.utf16Range = utf16Range
    }

    public var wordCount: Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    /// Le même texte, unité UTF-16 par unité, à la même place dans une nouvelle lecture du champ : rien n'a bougé
    /// depuis la demande, l'acceptation peut remplacer. Faux si le paragraphe sort de la fenêtre lue.
    public func isUnchanged(in snapshot: FieldSnapshot) -> Bool {
        let units = snapshot.text.utf16
        let local = utf16Range.lowerBound - snapshot.textStartUTF16
        guard local >= 0, local + utf16Range.count <= units.count else { return false }
        return units.dropFirst(local).prefix(utf16Range.count).elementsEqual(text.utf16)
    }

    /// La ligne qui contient le curseur, ou nil s'il ne faut rien envoyer :
    /// trop court, sans lettre (codes, numéros), trop long, ou coupé par un bord de la fenêtre lue.
    public static func around(_ field: FieldSnapshot, maxWords: Int = 200, minWords: Int = 3) -> TextBlock? {
        guard let cursor = field.cursorInWindow else { return nil }
        let text = field.text as NSString
        let start = lineStart(in: text, before: cursor)
        let end = lineEnd(in: text, from: cursor)
        guard end > start else { return nil }
        if start == 0 && field.isClippedBefore { return nil }
        if end == text.length && field.isClippedAfter { return nil }

        let block = TextBlock(
            text: text.substring(with: NSRange(location: start, length: end - start)),
            utf16Range: (field.textStartUTF16 + start)..<(field.textStartUTF16 + end)
        )
        guard block.text.contains(where: \.isLetter) else { return nil }
        guard (minWords...maxWords).contains(block.wordCount) else { return nil }
        return block
    }

    /// Juste après le saut de ligne qui précède `offset`, ou 0.
    private static func lineStart(in text: NSString, before offset: Int) -> Int {
        var index = offset
        while index > 0, !isLineBreak(text.character(at: index - 1)) { index -= 1 }
        return index
    }

    /// Le saut de ligne qui suit `offset`, ou la fin du texte.
    private static func lineEnd(in text: NSString, from offset: Int) -> Int {
        var index = offset
        while index < text.length, !isLineBreak(text.character(at: index)) { index += 1 }
        return index
    }

    /// Les sauts de ligne de `Character.isNewline`, tous d'une seule unité UTF-16 (`\r\n` en compte deux).
    private static func isLineBreak(_ unit: unichar) -> Bool {
        Unicode.Scalar(unit).map { Character($0).isNewline } ?? false
    }
}
