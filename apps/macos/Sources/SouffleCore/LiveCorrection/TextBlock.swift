import Foundation

/// Le paragraphe où se trouve le curseur : ce qui part à la correction, et ce que l'acceptation remplace.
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

    /// Le paragraphe (délimité par une ligne vide) qui contient le curseur, ou nil s'il ne faut rien envoyer :
    /// trop court, sans lettre (codes, numéros), trop long, ou coupé par un bord de la fenêtre lue.
    public static func around(_ field: FieldSnapshot, maxWords: Int = 200, minWords: Int = 4) -> TextBlock? {
        guard let cursor = field.cursorInWindow else { return nil }
        let text = field.text as NSString
        let start = paragraphStart(in: text, before: cursor)
        let end = paragraphEnd(in: text, from: cursor)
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

    /// Juste après la ligne vide qui précède `offset`, ou 0.
    private static func paragraphStart(in text: NSString, before offset: Int) -> Int {
        var newlines = 0
        var index = offset - 1
        while index >= 0 {
            newlines = text.character(at: index) == 0x0A ? newlines + 1 : 0
            if newlines == 2 { return index + 2 }
            index -= 1
        }
        return 0
    }

    /// Le premier saut de ligne de la ligne vide qui suit `offset`, ou la fin du texte.
    private static func paragraphEnd(in text: NSString, from offset: Int) -> Int {
        var newlines = 0
        var index = offset
        while index < text.length {
            newlines = text.character(at: index) == 0x0A ? newlines + 1 : 0
            if newlines == 2 { return index - 1 }
            index += 1
        }
        return text.length
    }
}
