import Foundation

/// Ce qu'une correction ne fait jamais, quoi que réponde le modèle : donner un ton de courrier à un message, finir une
/// phrase ou un mot que la personne est en train de taper. La consigne le demande aussi ; ici, c'est certain.
public enum CorrectionRestraint {
    private static let highSigns = "?!:;»"
    private static let endingSigns = CharacterSet(charactersIn: ".?!…,;:").union(.whitespaces)

    public static func apply(_ reply: CorrectionReply, to block: TextBlock, style: AppStyle) -> CorrectionReply {
        guard reply.shouldCorrect else { return reply }
        let diff = CorrectionDiff(original: block.text, corrected: reply.corrected)
        guard diff.keepsLineBreaks, !diff.isRewrite else { return reply }
        let text = block.text as NSString
        let kept = diff.changes.compactMap { change -> TextEdit? in
            let typed = text.substring(with: NSRange(change.utf16Range))
            var new = change.replacement
            if change.utf16Range.lowerBound == 0 { new = listMarker(of: typed, missingFrom: new) + new }
            if change.utf16Range.upperBound == text.length { new = leavingOpen(new, typed: typed, line: block.text) }
            if !style.startsWithCapitals, CorrectionAutomatic.startsSentence(text.substring(to: change.utf16Range.lowerBound)) {
                new = keepingSmallLetter(new, typed: typed)
            }
            let next = change.utf16Range.upperBound < text.length
                ? text.substring(with: NSRange(location: change.utf16Range.upperBound, length: 1)) : ""
            new = joiningHighSigns(new, next: next)
            return new == typed ? nil : TextEdit(utf16Range: change.utf16Range, replacement: new)
        }
        guard kept != diff.changes else { return reply }
        guard !kept.isEmpty else { return CorrectionReply(shouldCorrect: false, corrected: "") }
        return CorrectionReply(shouldCorrect: true, corrected: CorrectionFilter.rebuild(block.text, keeping: kept),
                               changes: reply.changes)
    }

    /// Les signes qui ouvrent la ligne (« - », « • ») et que la réponse a perdus.
    private static func listMarker(of typed: String, missingFrom new: String) -> String {
        let marker = typed.prefix { !$0.isLetter && !$0.isNumber }
        return marker.contains(where: { !$0.isWhitespace }) && !new.hasPrefix(marker) ? String(marker) : ""
    }

    /// La fin de la ligne reste ouverte : ni signe ajouté, ni mot complété.
    private static func leavingOpen(_ new: String, typed: String, line: String) -> String {
        guard let last = line.last, last.isLetter || last.isNumber else { return new }
        let bare = trimmingEnd(new)
        guard let typedWord = Token.split(typed).last, typedWord.isWord,
              let newWord = Token.split(bare).last, newWord.isWord,
              newWord.text.count > typedWord.text.count, newWord.text.lowercased().hasPrefix(typedWord.text.lowercased())
        else { return bare }
        return String(bare.dropLast(newWord.text.count)) + typedWord.text
    }

    private static func trimmingEnd(_ text: String) -> String {
        var scalars = text.unicodeScalars
        while let last = scalars.last, endingSigns.contains(last) { scalars.removeLast() }
        return String(scalars)
    }

    private static func keepingSmallLetter(_ new: String, typed: String) -> String {
        guard let old = typed.first, old.isLowercase, let first = new.first, first.isUppercase else { return new }
        return first.lowercased() + new.dropFirst()
    }

    /// « dossier? » → « dossier ? » : l'espace ajouté est insécable, le signe ne passe pas seul à la ligne.
    private static func joiningHighSigns(_ new: String, next: String) -> String {
        let whole = Array(new + next)
        return String(new.indices.enumerated().map { offset, index in
            new[index] == " " && offset + 1 < whole.count && highSigns.contains(whole[offset + 1]) ? "\u{00A0}" : new[index]
        })
    }
}

public extension AppStyle {
    /// Un courrier ou un document commence ses phrases par une majuscule. Ailleurs, ce que la personne a tapé décide.
    var startsWithCapitals: Bool { self == .mail || self == .document }
}
