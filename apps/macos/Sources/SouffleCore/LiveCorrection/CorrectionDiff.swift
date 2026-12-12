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

/// Ce qui change entre le paragraphe tapé et sa correction, mot à mot, chaque ligne comparée à la sienne.
/// Sert à surligner les changements, à ne remplacer que la partie changée, et à refuser une réécriture ou une
/// réponse qui touche aux sauts de ligne.
public struct CorrectionDiff: Equatable, Sendable {
    /// Les changements, plages dans le texte d'origine.
    public let changes: [TextEdit]
    /// Les parties nouvelles, plages dans le texte corrigé (pour l'affichage).
    public let highlights: [Range<Int>]
    /// Un seul remplacement du premier au dernier changement : ce que l'acceptation colle. nil si rien ne change, ou
    /// si la réponse est refusée pour ses sauts de ligne (`keepsLineBreaks`) : rien à coller.
    public let covering: TextEdit?
    /// Part des mots touchés : au-delà d'un seuil, le modèle a réécrit au lieu de corriger.
    public let changedWordRatio: Double
    /// Faux pour une réponse refusée à cause de ses sauts de ligne. Deux raisons : elle n'a pas les mêmes (leur
    /// nombre, leur nature, leur ordre), ou un mot y change de ligne, ce qui met un saut de ligne entre d'autres mots
    /// qu'à la frappe (`movesWord(betweenLines:)` : ce que le code en voit, et ce qu'il ne voit pas).
    public let keepsLineBreaks: Bool

    public var isEmpty: Bool { changes.isEmpty }

    public init(original: String, corrected: String) {
        let originalText = original as NSString
        let correctedText = corrected as NSString
        let originalLines = Line.split(original)
        let correctedLines = Line.split(corrected)
        let sameLineBreaks = originalLines.map(\.separator) == correctedLines.map(\.separator)
        // Chaque ligne avec la sienne : un changement tient alors dans une ligne, jamais sur un saut de ligne. Sans
        // les mêmes sauts de ligne, le texte entier, seulement pour décrire la réponse refusée.
        let pairs = sameLineBreaks
            ? zip(originalLines, correctedLines).map { ($0.range, $1.range) }
            : [(0..<originalText.length, 0..<correctedText.length)]
        var hunksByLine: [[Hunk]] = []
        var originalWords = 0
        for (originalRange, correctedRange) in pairs {
            let old = Token.split(originalText.substring(with: NSRange(originalRange)), from: originalRange.lowerBound)
            let new = Token.split(correctedText.substring(with: NSRange(correctedRange)), from: correctedRange.lowerBound)
            hunksByLine.append(Self.hunks(old, new, originalEnd: originalRange.upperBound, correctedEnd: correctedRange.upperBound))
            originalWords += old.filter(\.isWord).count
        }
        let hunks = hunksByLine.flatMap { $0 }
        keepsLineBreaks = sameLineBreaks && !Self.movesWord(betweenLines: hunksByLine)

        changes = hunks.map { TextEdit(utf16Range: $0.original, replacement: correctedText.substring(with: NSRange($0.corrected))) }
        highlights = hunks.map(\.corrected).filter { !$0.isEmpty }
        if keepsLineBreaks, let first = hunks.first, let last = hunks.last {
            // Hors des changements, chaque ligne corrigée est la ligne tapée, et les sauts de ligne sont les mêmes :
            // ceux que le remplacement recouvre y sont donc tels quels, entre les mêmes jetons.
            let span = first.corrected.lowerBound..<last.corrected.upperBound
            covering = TextEdit(utf16Range: first.original.lowerBound..<last.original.upperBound,
                                replacement: correctedText.substring(with: NSRange(span)))
        } else {
            covering = nil
        }
        let removed = hunks.reduce(0) { $0 + $1.removedWords.count }
        let added = hunks.reduce(0) { $0 + $1.addedWords.count }
        changedWordRatio = Double(max(removed, added)) / Double(max(1, originalWords))
    }

    /// Une suite de jetons différents entre deux jetons communs, dans une ligne.
    struct Hunk {
        var original: Range<Int>
        var corrected: Range<Int>
        /// Les mots retirés et les mots ajoutés, en minuscules, accents gardés.
        var removedWords: [String] = []
        var addedWords: [String] = []
    }

    /// Un mot change de ligne, d'après les mots seuls : marqueurs de liste, retraits, ponctuation et lignes inchangées
    /// n'y changent rien. Deux signes, entre deux lignes différentes, où qu'elles soient dans le paragraphe :
    /// - un mot retiré de l'une est ajouté sur l'autre, casse ignorée (« ce\nsoir » → « ce soir\n ») ;
    /// - un changement de l'une ajoute plus de mots qu'il n'en retire et un changement de l'autre en retire plus qu'il
    ///   n'en ajoute (« ce\nsior » → « ce soir\n », où le mot déplacé est corrigé en route).
    /// Une faute corrigée sur chaque ligne (« sior\nachter » → « soir\nacheter ») n'est ni l'un ni l'autre.
    /// Refusé à tort, par prudence : un mot en plus sur une ligne et un mot en moins sur une autre, que ce dernier soit
    /// un doublon retiré ou deux mots réunis (« c est » → « c'est » compte pour un mot perdu) ; deux lignes qui
    /// échangent le même mot (« a »/« à »).
    /// Limite : un mot déplacé et corrigé en route change encore de ligne quand l'une des deux lignes garde son compte
    /// de mots dans chacun de ses changements : « ce ce\nsior » → « ce soir\n », « à le\nmarshé » → « au marché\n »,
    /// un mot coupé ou collé (« acheter\n3pommes » → « acheter 3\npommes »). La réponse est alors proposée, et collée
    /// si elle est acceptée. Comparer la ressemblance des mots retirés et ajoutés en fermerait une partie ; ce n'est
    /// pas fait.
    static func movesWord(betweenLines hunksByLine: [[Hunk]]) -> Bool {
        let lines = hunksByLine.filter { !$0.isEmpty }.map(LineWords.init)
        return lines.indices.contains { from in
            lines.indices.contains { to in
                from != to && (!lines[from].removed.isDisjoint(with: lines[to].added)
                               || lines[from].losesWords && lines[to].gainsWords)
            }
        }
    }

    /// Les mots qu'une ligne perd et gagne dans la correction.
    private struct LineWords {
        let removed: Set<String>
        let added: Set<String>
        /// Un changement de la ligne retire plus de mots qu'il n'en ajoute.
        let losesWords: Bool
        /// Un changement de la ligne ajoute plus de mots qu'il n'en retire.
        let gainsWords: Bool

        init(_ hunks: [Hunk]) {
            removed = Set(hunks.flatMap(\.removedWords))
            added = Set(hunks.flatMap(\.addedWords))
            losesWords = hunks.contains { $0.removedWords.count > $0.addedWords.count }
            gainsWords = hunks.contains { $0.addedWords.count > $0.removedWords.count }
        }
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
                if old[i].isWord { hunk.removedWords.append(old[i].text.lowercased()) }
                i += 1
            } else {
                hunk.corrected = hunk.corrected.lowerBound..<new[j].range.upperBound
                if new[j].isWord { hunk.addedWords.append(new[j].text.lowercased()) }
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
