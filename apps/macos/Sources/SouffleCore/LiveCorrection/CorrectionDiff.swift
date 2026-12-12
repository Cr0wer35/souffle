import Foundation

/// Un remplacement dans un texte : une plage UTF-16 et ce qui la remplace.
public struct TextEdit: Equatable, Sendable {
    public let utf16Range: Range<Int>
    public let replacement: String

    public init(utf16Range: Range<Int>, replacement: String) {
        self.utf16Range = utf16Range
        self.replacement = replacement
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

/// Ce qui change entre le paragraphe tapé et sa correction, mot à mot, ligne à ligne.
/// Sert à surligner les changements, à ne remplacer que la partie changée, et à refuser une réécriture ou une
/// réponse qui touche aux sauts de ligne.
public struct CorrectionDiff: Equatable, Sendable {
    /// Les changements, plages dans le texte d'origine.
    public let changes: [TextEdit]
    /// Les parties nouvelles, plages dans le texte corrigé (pour l'affichage).
    public let highlights: [Range<Int>]
    /// Un seul remplacement du premier au dernier changement : ce que l'acceptation colle. nil si rien ne change, ou
    /// si la réponse touche aux sauts de ligne : rien à coller.
    public let covering: TextEdit?
    /// Part des mots touchés : au-delà d'un seuil, le modèle a réécrit au lieu de corriger.
    public let changedWordRatio: Double
    /// Mêmes lignes, mêmes sauts de ligne, entre les mêmes mots : un saut de ligne n'entre alors jamais dans un
    /// changement et aucun mot ne passe d'une ligne à l'autre. Faux si la réponse en ajoute, en retire, en remplace ou
    /// en déplace un (essai en direct du 2026-12-12 : deux lignes de Notes collées par l'acceptation ; relecture du
    /// même jour : « ce\nsoir » → « ce soir\n ») ; la correction est alors refusée.
    public let keepsLineBreaks: Bool

    public var isEmpty: Bool { changes.isEmpty }

    public init(original: String, corrected: String) {
        let originalLines = Line.split(original)
        let correctedLines = Line.split(corrected)
        let sameSeparators = originalLines.map(\.separator) == correctedLines.map(\.separator)
        // Ligne à ligne, chaque ligne avec la sienne ; sinon le texte entier, pour décrire la réponse refusée.
        let pairs = sameSeparators
            ? zip(originalLines, correctedLines).map { ($0.range, $1.range) }
            : [(0..<(original as NSString).length, 0..<(corrected as NSString).length)]
        let originalText = original as NSString
        let correctedText = corrected as NSString
        var hunks: [Hunk] = []
        var originalWords = 0
        var wordCrossesBreak = false
        // Le changement qui touche la fin de la ligne précédente, s'il y en a un.
        var previousEnd: Hunk?
        for (originalRange, correctedRange) in pairs {
            let old = Token.split(originalText.substring(with: NSRange(originalRange)), from: originalRange.lowerBound)
            let new = Token.split(correctedText.substring(with: NSRange(correctedRange)), from: correctedRange.lowerBound)
            let lineHunks = Self.hunks(old, new, originalEnd: originalRange.upperBound, correctedEnd: correctedRange.upperBound)
            if let end = previousEnd, let start = lineHunks.first, start.original.lowerBound == originalRange.lowerBound,
               end.changesWordCount || start.changesWordCount {
                wordCrossesBreak = true
            }
            previousEnd = lineHunks.last.flatMap { $0.original.upperBound == originalRange.upperBound ? $0 : nil }
            hunks += lineHunks
            originalWords += old.filter(\.isWord).count
        }
        keepsLineBreaks = sameSeparators && !wordCrossesBreak

        changes = hunks.map { TextEdit(utf16Range: $0.original, replacement: correctedText.substring(with: NSRange($0.corrected))) }
        highlights = hunks.map(\.corrected).filter { !$0.isEmpty }
        if keepsLineBreaks, let first = hunks.first, let last = hunks.last {
            // Entre deux changements, le texte corrigé est celui d'origine : mêmes jetons, mêmes sauts de ligne.
            let span = first.corrected.lowerBound..<last.corrected.upperBound
            covering = TextEdit(utf16Range: first.original.lowerBound..<last.original.upperBound,
                                replacement: correctedText.substring(with: NSRange(span)))
        } else {
            covering = nil
        }
        let removed = hunks.reduce(0) { $0 + $1.removedWords }
        let added = hunks.reduce(0) { $0 + $1.addedWords }
        changedWordRatio = Double(max(removed, added)) / Double(max(1, originalWords))
    }

    /// Une suite de jetons différents entre deux jetons communs.
    struct Hunk {
        var original: Range<Int>
        var corrected: Range<Int>
        var removedWords = 0
        var addedWords = 0

        /// Des deux côtés d'un saut de ligne, deux changements qui ajoutent ou retirent un mot : un mot a pu passer d'une
        /// ligne à l'autre (« ce\nsoir » → « ce soir\n »). Deux mots corrigés de part et d'autre ne déplacent rien.
        var changesWordCount: Bool { removedWords != addedWords }
    }

    /// Plus longue sous-suite commune des jetons, puis regroupement de ce qui n'y est pas. `originalEnd` et
    /// `correctedEnd` : fin des textes comparés (une ligne), où commence un ajout en fin de ligne.
    static func hunks(_ old: [Token], _ new: [Token], originalEnd: Int, correctedEnd: Int) -> [Hunk] {
        let lcs = suffixLCS(old, new)
        let width = new.count + 1
        var hunks: [Hunk] = []
        var current: Hunk?
        var i = 0, j = 0
        // Début du prochain jeton, ou fin du texte : là où commence un changement fait d'ajouts seuls.
        func oldPosition() -> Int { i < old.count ? old[i].range.lowerBound : originalEnd }
        func newPosition() -> Int { j < new.count ? new[j].range.lowerBound : correctedEnd }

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

    /// `offset` : position UTF-16 du début de `string` dans le texte entier.
    static func split(_ string: String, from offset: Int = 0) -> [Token] {
        var tokens: [Token] = []
        var index = string.startIndex
        var offset = offset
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

/// Une ligne d'un texte : sa plage UTF-16, sans le saut de ligne qui la termine (nil pour la dernière).
struct Line {
    let range: Range<Int>
    let separator: Character?

    /// `\n`, `\r\n`, séparateur de ligne ou de paragraphe Unicode : tout ce que `Character.isNewline` reconnaît.
    static func split(_ string: String) -> [Line] {
        var lines: [Line] = []
        var start = 0
        var offset = 0
        for character in string {
            if character.isNewline {
                lines.append(Line(range: start..<offset, separator: character))
                offset += character.utf16.count
                start = offset
            } else {
                offset += character.utf16.count
            }
        }
        lines.append(Line(range: start..<offset, separator: nil))
        return lines
    }
}
