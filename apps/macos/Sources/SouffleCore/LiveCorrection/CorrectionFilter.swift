import Foundation

/// Avant qu'une correction soit montrée, retire les changements qu'il ne faut pas proposer : un mot du dictionnaire,
/// tel qu'il y est écrit, n'est jamais touché ; un mot ignoré deux fois n'est plus proposé. Le paragraphe corrigé
/// est reconstruit avec les seuls changements gardés. Une réécriture (`CorrectionDiff.isRewrite`) et une réponse qui
/// touche aux sauts de ligne restent intactes : retirer des changements ne doit jamais les faire passer sous les
/// gardes de la machine, qui les refuse.
public enum CorrectionFilter {
    public static func apply(_ reply: CorrectionReply, to block: TextBlock, dictionary: [String],
                             memory: CorrectionMemory) -> CorrectionReply {
        keep(reply, for: block) { change in
            guard let span = CorrectionSpan.span(for: change, in: block, described: []) else { return true }
            let typed = (block.text as NSString).substring(with: NSRange(change.utf16Range))
            return !memory.isSilenced(span.from)
                && !dictionary.contains { !$0.isEmpty && (CorrectionSpan.containsWords(span.from, $0)
                                                           || CorrectionSpan.containsWords(typed, $0)) }
        }
    }

    /// La réponse réduite aux changements que `isKept` garde.
    static func keep(_ reply: CorrectionReply, for block: TextBlock, where isKept: (TextEdit) -> Bool) -> CorrectionReply {
        guard reply.shouldCorrect else { return reply }
        let diff = CorrectionDiff(original: block.text, corrected: reply.corrected)
        guard diff.keepsLineBreaks, !diff.isRewrite else { return reply }
        let kept = diff.changes.filter(isKept)
        guard kept.count != diff.changes.count else { return reply }
        // Un mot déplacé est un retrait et un ajout : n'en garder qu'un perdrait ou doublerait le mot.
        guard WordCount(typed: block.text, corrected: reply.corrected).allow(rebuild(block.text, keeping: kept)) else {
            return reduced(reply, to: [], in: block)
        }
        return reduced(reply, to: kept, in: block)
    }

    /// La réponse refaite avec ces seuls changements ; sans aucun, il n'y a rien à corriger.
    static func reduced(_ reply: CorrectionReply, to kept: [TextEdit], in block: TextBlock) -> CorrectionReply {
        CorrectionReply(shouldCorrect: !kept.isEmpty, corrected: kept.isEmpty ? "" : rebuild(block.text, keeping: kept),
                        changes: kept.isEmpty ? [] : reply.changes, holdsLastWord: reply.holdsLastWord)
    }

    /// Le paragraphe tapé avec ces seuls changements (plages UTF-16 disjointes, dans l'ordre). Partagé avec
    /// `CorrectionAutomatic`.
    static func rebuild(_ typed: String, keeping changes: [TextEdit]) -> String {
        let text = typed as NSString
        var result = ""
        var position = 0
        for change in changes.sorted(by: { $0.utf16Range.lowerBound < $1.utf16Range.lowerBound }) {
            result += text.substring(with: NSRange(location: position, length: change.utf16Range.lowerBound - position))
            result += change.replacement
            position = change.utf16Range.upperBound
        }
        return result + text.substring(from: position)
    }
}
