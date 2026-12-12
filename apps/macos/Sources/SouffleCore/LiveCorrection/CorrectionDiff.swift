import Foundation

/// Un remplacement dans un texte : une plage UTF-16 et ce qui la remplace.
public struct TextEdit: Equatable, Sendable {
    public let utf16Range: Range<Int>
    public let replacement: String

    public init(utf16Range: Range<Int>, replacement: String) {
        self.utf16Range = utf16Range
        self.replacement = replacement
    }

    /// Le collage a eu lieu : le curseur à remettre (`cursorAfter`, calculé avant), décalé de ce qui a été tapé juste
    /// après Cmd+V s'il était derrière le remplacement ; nil tant que le collage n'est pas là. La longueur seule ne
    /// suffit pas (remplacement de même longueur), le texte seul non plus (« de de » → « de » : « de » y est déjà).
    /// Avec du texte en plus, il faut aussi le curseur juste derrière lui : avant le collage, la plage est encore
    /// sélectionnée.
    public func cursorAfterPaste(_ cursorAfter: Int, in value: String, selection: Range<Int>?,
                                 fieldLengthBefore: Int) -> Int? {
        let units = value.utf16
        let typed = units.count - (fieldLengthBefore - utf16Range.count + replacement.utf16.count)
        let end = utf16Range.lowerBound + replacement.utf16.count
        guard typed >= 0,
              units.dropFirst(utf16Range.lowerBound).prefix(replacement.utf16.count).elementsEqual(replacement.utf16) else {
            return nil
        }
        if typed == 0 { return cursorAfter }
        guard selection == (end + typed)..<(end + typed) else { return nil }
        return cursorAfter >= end ? cursorAfter + typed : cursorAfter
    }

    /// Acceptation annulée après avoir sélectionné la plage : si elle est toujours sélectionnée telle quelle, le curseur
    /// revient où il était (décalé de l'écart de longueur s'il était après), pour que la touche suivante ne la remplace
    /// pas. Sinon (nil), la touche de l'utilisateur a déjà pris la sélection : on ne touche plus au champ.
    public func caretAfterCancel(selectionNow: Range<Int>?, cursorBefore: Int, lengthBefore: Int, lengthNow: Int) -> Int? {
        guard selectionNow == utf16Range else { return nil }
        return cursorBefore >= utf16Range.upperBound ? cursorBefore + lengthNow - lengthBefore : cursorBefore
    }

    /// Le même remplacement, décalé (d'un paragraphe vers le champ entier).
    public func shifted(by offset: Int) -> TextEdit {
        TextEdit(utf16Range: (utf16Range.lowerBound + offset)..<(utf16Range.upperBound + offset), replacement: replacement)
    }
}

/// Ce qui change entre le paragraphe tapé et sa correction, mot à mot.
/// Sert à surligner les changements, à ne remplacer que la partie changée, et à refuser une réécriture.
public struct CorrectionDiff: Equatable, Sendable {
    /// Les changements, plages dans le texte d'origine.
    public let changes: [TextEdit]
    /// Les parties nouvelles, plages dans le texte corrigé (pour l'affichage).
    public let highlights: [Range<Int>]
    /// Un seul remplacement du premier au dernier changement : ce que l'acceptation colle.
    public let covering: TextEdit?
    /// Part des mots touchés : au-delà d'un seuil, le modèle a réécrit au lieu de corriger.
    public let changedWordRatio: Double

    public var isEmpty: Bool { changes.isEmpty }

    public init(original: String, corrected: String) {
        let old = Token.split(original)
        let new = Token.split(corrected)
        let hunks = Self.hunks(old, new, originalLength: (original as NSString).length,
                               correctedLength: (corrected as NSString).length)
        let correctedText = corrected as NSString

        changes = hunks.map { TextEdit(utf16Range: $0.original, replacement: correctedText.substring(with: NSRange($0.corrected))) }
        highlights = hunks.map(\.corrected).filter { !$0.isEmpty }
        if let first = hunks.first, let last = hunks.last {
            let span = first.corrected.lowerBound..<last.corrected.upperBound
            covering = TextEdit(utf16Range: first.original.lowerBound..<last.original.upperBound,
                                replacement: correctedText.substring(with: NSRange(span)))
        } else {
            covering = nil
        }
        let removed = hunks.reduce(0) { $0 + $1.removedWords }
        let added = hunks.reduce(0) { $0 + $1.addedWords }
        let originalWords = old.filter(\.isWord).count
        changedWordRatio = Double(max(removed, added)) / Double(max(1, originalWords))
    }

    /// Une suite de jetons différents entre deux jetons communs.
    struct Hunk {
        var original: Range<Int>
        var corrected: Range<Int>
        var removedWords = 0
        var addedWords = 0
    }

    /// Plus longue sous-suite commune des jetons, puis regroupement de ce qui n'y est pas.
    static func hunks(_ old: [Token], _ new: [Token], originalLength: Int, correctedLength: Int) -> [Hunk] {
        let lcs = suffixLCS(old, new)
        let width = new.count + 1
        var hunks: [Hunk] = []
        var current: Hunk?
        var i = 0, j = 0
        // Début du prochain jeton, ou fin du texte : là où commence un changement fait d'ajouts seuls.
        func oldPosition() -> Int { i < old.count ? old[i].range.lowerBound : originalLength }
        func newPosition() -> Int { j < new.count ? new[j].range.lowerBound : correctedLength }

        while i < old.count || j < new.count {
            if i < old.count, j < new.count, old[i].text == new[j].text {
                if let hunk = current { hunks.append(hunk); current = nil }
                i += 1; j += 1
                continue
            }
            var hunk = current ?? Hunk(original: oldPosition()..<oldPosition(), corrected: newPosition()..<newPosition())
            if j == new.count || (i < old.count && lcs[(i + 1) * width + j] >= lcs[i * width + j + 1]) {
                hunk.original = hunk.original.lowerBound..<old[i].range.upperBound
                if old[i].isWord { hunk.removedWords += 1 }
                i += 1
            } else {
                hunk.corrected = hunk.corrected.lowerBound..<new[j].range.upperBound
                if new[j].isWord { hunk.addedWords += 1 }
                j += 1
            }
            current = hunk
        }
        if let hunk = current { hunks.append(hunk) }
        return hunks
    }

    /// `lcs[i * (new.count + 1) + j]` : longueur de la plus longue sous-suite commune de `old[i...]` et `new[j...]`.
    private static func suffixLCS(_ old: [Token], _ new: [Token]) -> [Int] {
        let width = new.count + 1
        var lcs = [Int](repeating: 0, count: (old.count + 1) * width)
        for i in stride(from: old.count - 1, through: 0, by: -1) {
            for j in stride(from: new.count - 1, through: 0, by: -1) {
                lcs[i * width + j] = old[i].text == new[j].text
                    ? lcs[(i + 1) * width + j + 1] + 1
                    : max(lcs[(i + 1) * width + j], lcs[i * width + j + 1])
            }
        }
        return lcs
    }
}

/// Un mot (lettres, chiffres, apostrophes internes), une suite d'espaces, ou un signe isolé.
struct Token {
    let text: Substring
    let range: Range<Int>
    let isWord: Bool

    static func split(_ string: String) -> [Token] {
        var tokens: [Token] = []
        var index = string.startIndex
        var offset = 0
        while index < string.endIndex {
            let kind = Kind(string[index])
            var end = string.index(after: index)
            var length = string[index].utf16.count
            if kind != .other {
                while end < string.endIndex, Kind(string[end]) == kind || kind == .word && isInnerApostrophe(string, end) {
                    length += string[end].utf16.count
                    end = string.index(after: end)
                }
            }
            tokens.append(Token(text: string[index..<end], range: offset..<(offset + length), isWord: kind == .word))
            offset += length
            index = end
        }
        return tokens
    }

    /// « j'aimerais », « aujourd’hui » : une apostrophe suivie d'une lettre reste dans le mot.
    private static func isInnerApostrophe(_ string: String, _ index: String.Index) -> Bool {
        guard "'’".contains(string[index]) else { return false }
        let next = string.index(after: index)
        return next < string.endIndex && string[next].isLetter
    }

    enum Kind {
        case word, space, other
        init(_ character: Character) {
            if character.isLetter || character.isNumber { self = .word }
            else if character.isWhitespace { self = .space }
            else { self = .other }
        }
    }
}
