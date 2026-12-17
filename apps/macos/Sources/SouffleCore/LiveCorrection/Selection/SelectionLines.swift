import Foundation

/// Le texte sélectionné, ligne par ligne : ce qui part à la correction quand la personne la demande sur des mots choisis.
/// Chaque ligne garde sa place dans le champ et se colle seule : un collage par-dessus un saut de ligne change le style
/// de la suivante (`TextBlock`).
public struct SelectionLines: Equatable, Sendable {
    public static let maxCharacters = 2000

    public enum Reading: Equatable, Sendable {
        case tooLong
        /// Aucune lettre : rien à envoyer.
        case nothing
        case lines(SelectionLines)
    }

    public enum Outcome: Equatable, Sendable {
        /// Réponse illisible, lignes perdues ou ajoutées, ou texte réécrit sans qu'on l'ait demandé.
        case unreadable
        case clean
        case corrected(SelectionCorrection)
    }

    private struct Line: Equatable {
        /// Plage relative à la sélection, sans les espaces du bord.
        let block: TextBlock
        /// Des mots pris dans une phrase : ni majuscule ni point final à leur donner.
        let isCut: Bool
    }

    let text: String
    /// Début de la sélection dans le champ ; nil : l'app ne dit pas où elle est.
    let start: Int?
    private let lines: [Line]

    /// Les lignes, à leur place dans le champ (dans la sélection, si l'app ne dit pas où elle est).
    var blocks: [TextBlock] { lines.map { $0.block.shifted(by: start ?? 0) } }

    /// Ce qui est envoyé : les seules lignes qui ont des lettres, chacune derrière son numéro (`SelectionPrompt.lines`).
    public var request: String {
        lines.enumerated().map { "[\($0.offset + 1)] \($0.element.block.text)" }.joined(separator: "\n")
    }

    /// Les lignes de la réponse, par leurs numéros. Un saut de ligne ajouté dans l'une d'elles redevient une espace. nil :
    /// un numéro manque, est en double ou n'est pas à sa place.
    private func answered(_ corrected: String) -> [String]? {
        var found: [String] = []
        for piece in corrected.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) where !piece.isEmpty {
            let marker = "[\(found.count + 1)]"
            if piece.hasPrefix(marker) {
                found.append(piece.dropFirst(marker.count).trimmingCharacters(in: .whitespaces))
            } else if let last = found.popLast(), piece.firstMatch(of: /^\[\d+\]/) == nil {
                found.append(last + " " + piece)
            } else {
                return nil
            }
        }
        return found.count == lines.count && !found.contains("") ? found : nil
    }

    /// `field` : le texte entier du champ, pour savoir si la sélection coupe une ligne.
    public static func read(_ selected: String, start: Int?, in field: String) -> Reading {
        guard selected.count <= maxCharacters else { return .tooLong }
        let pieces = pieces(of: selected)
        let cutsStart = start.map { !endsLine(field.utf16.prefix($0).reversed()) } ?? false
        let cutsEnd = start.map { !endsLine(field.utf16.dropFirst($0 + selected.utf16.count)) } ?? false
        let lines = pieces.enumerated().compactMap { index, piece -> Line? in
            guard piece.text.contains(where: \.isLetter) else { return nil }
            return Line(block: piece, isCut: index == 0 && cutsStart || index == pieces.count - 1 && cutsEnd)
        }
        return lines.isEmpty ? .nothing : .lines(SelectionLines(text: selected, start: start, lines: lines))
    }

    /// Chaque ligne, même vide, sans ses espaces du bord.
    private static func pieces(of selected: String) -> [TextBlock] {
        var offset = 0
        return selected.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            let leading = line.prefix(while: \.isWhitespace).utf16.count
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = offset + (trimmed.isEmpty ? 0 : leading)
            offset += line.utf16.count
            if line.endIndex < selected.endIndex { offset += selected[line.endIndex].utf16.count }
            return TextBlock(text: trimmed, utf16Range: lower..<(lower + trimmed.utf16.count))
        }
    }

    /// Rien que des espaces jusqu'au saut de ligne, ou jusqu'au bout du champ.
    private static func endsLine(_ units: some Sequence<UInt16>) -> Bool {
        let next = units.lazy.map { Unicode.Scalar($0).map(Character.init) ?? "x" }.first { !$0.isWhitespace || $0.isNewline }
        return next?.isNewline ?? true
    }

    /// Ce que la réponse change. `rewrites` : la personne a ses propres consignes, une ligne réécrite est permise ;
    /// sinon les gardes de la correction s'appliquent ligne par ligne. `filter` : les mots à laisser tels quels.
    public func outcome(of reply: CorrectionReply?, style: AppStyle, extras: CorrectionExtras, rewrites: Bool,
                        filter: (CorrectionReply, TextBlock) -> CorrectionReply = { reply, _ in reply }) -> Outcome {
        guard let reply else { return .unreadable }
        guard reply.shouldCorrect else { return .clean }
        guard let corrected = answered(reply.corrected) else { return .unreadable }
        var changes: [SelectionCorrection.LineChange] = []
        var isRewritten = false
        for (line, new) in zip(lines, corrected) {
            let diff = CorrectionDiff(original: line.block.text, corrected: rewrites ? new : filter(
                restrained(new, for: line, described: reply.changes, style: style, extras: extras), line.block).text(for: line.block))
            guard !diff.isEmpty else { continue }
            if diff.isRewrite, !rewrites { isRewritten = true } else { changes.append(.init(block: line.block, diff: diff)) }
        }
        guard !changes.isEmpty else { return isRewritten ? .unreadable : .clean }
        return .corrected(SelectionCorrection(text: text, start: start, lines: changes))
    }

    private func restrained(_ new: String, for line: Line, described: [CorrectionReply.Change], style: AppStyle,
                            extras: CorrectionExtras) -> CorrectionReply {
        CorrectionRestraint.apply(CorrectionReply(shouldCorrect: true, corrected: new, changes: described), to: line.block,
                                  style: line.isCut ? .message : style,
                                  extras: line.isCut ? extras.subtracting(.punctuation) : extras, stillTyping: false)
    }
}

private extension CorrectionReply {
    func text(for block: TextBlock) -> String { shouldCorrect ? corrected : block.text }
}

extension TextBlock {
    func shifted(by offset: Int) -> TextBlock {
        TextBlock(text: text, utf16Range: (utf16Range.lowerBound + offset)..<(utf16Range.upperBound + offset))
    }
}
