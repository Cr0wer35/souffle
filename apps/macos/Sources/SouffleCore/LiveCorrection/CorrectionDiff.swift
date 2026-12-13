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

/// Ce qui change entre la ligne tapée et sa correction, mot à mot.
/// Sert à surligner les changements, à ne remplacer que la partie changée, et à refuser une réécriture ou une réponse
/// qui touche aux sauts de ligne.
public struct CorrectionDiff: Equatable, Sendable {
    /// Les changements, plages dans le texte d'origine.
    public let changes: [TextEdit]
    /// Les parties nouvelles, plages dans le texte corrigé (pour l'affichage).
    public let highlights: [Range<Int>]
    /// Un seul remplacement du premier au dernier changement : ce que l'acceptation colle. nil si rien ne change, ou
    /// si la réponse touche aux sauts de ligne.
    public let covering: TextEdit?
    /// Le modèle a réécrit au lieu de corriger : plus de la moitié des mots touchés, et pas seulement pour quelques
    /// lettres. Les mots seuls ne suffisent pas : dans une ligne courte, quatre fautes sur sept mots les dépassent.
    public let isRewrite: Bool
    /// La réponse a les sauts de ligne du texte tapé. Une ligne envoyée n'en a aucun (`TextBlock`) : la réponse non plus.
    public let keepsLineBreaks: Bool

    public var isEmpty: Bool { changes.isEmpty }

    public init(original: String, corrected: String) {
        let old = Token.split(original)
        let new = Token.split(corrected)
        let hunks = Self.hunks(old, new, originalLength: (original as NSString).length,
                               correctedLength: (corrected as NSString).length)
        let correctedText = corrected as NSString
        keepsLineBreaks = original.filter(\.isNewline) == corrected.filter(\.isNewline)

        changes = hunks.map { TextEdit(utf16Range: $0.original, replacement: correctedText.substring(with: NSRange($0.corrected))) }
        highlights = hunks.map(\.corrected).filter { !$0.isEmpty }
        if keepsLineBreaks, let first = hunks.first, let last = hunks.last {
            let span = first.corrected.lowerBound..<last.corrected.upperBound
            covering = TextEdit(utf16Range: first.original.lowerBound..<last.original.upperBound,
                                replacement: correctedText.substring(with: NSRange(span)))
        } else {
            covering = nil
        }
        let removed = hunks.reduce(0) { $0 + $1.removedWords }
        let added = hunks.reduce(0) { $0 + $1.addedWords }
        let originalWords = old.filter(\.isWord).count
        let manyWords = Double(max(removed, added)) > Self.maxChangedWords * Double(max(1, originalWords))
        // Compté seulement si les mots dépassent : le calcul est quadratique.
        isRewrite = manyWords && Self.changedLetters(changes, in: original) > Self.maxChangedLetters
    }

    private static let maxChangedWords = 0.5
    /// Choisi sur des paires écrites à la main (relecture du 2026-12-13). Aucun seuil ne sépare tout : une traduction
    /// entre mots qui se ressemblent passe dessous, une ligne très courte en phonétique (« ta vu sa ») est refusée.
    private static let maxChangedLetters = 0.65

    /// Part des lettres changées dans les seuls mots touchés, de 0 à 1 : ceux qui restent n'excusent pas une réécriture.
    private static func changedLetters(_ changes: [TextEdit], in original: String) -> Double {
        let text = original as NSString
        var changed = 0, total = 0
        for change in changes {
            let old = Array(text.substring(with: NSRange(change.utf16Range))), new = Array(change.replacement)
            changed += editDistance(old, new)
            total += max(old.count, new.count)
        }
        return Double(changed) / Double(max(1, total))
    }

    /// Distance de Levenshtein : lettres à ajouter, retirer ou remplacer pour passer de l'un à l'autre.
    static func editDistance(_ old: [Character], _ new: [Character]) -> Int {
        var previous = Array(0...new.count)
        for (i, oldLetter) in old.enumerated() {
            var row = [i + 1]
            row.reserveCapacity(new.count + 1)
            for (j, newLetter) in new.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (oldLetter == newLetter ? 0 : 1)))
            }
            previous = row
        }
        return previous[new.count]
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
    var isSpace: Bool { text.first?.isWhitespace ?? false }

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
