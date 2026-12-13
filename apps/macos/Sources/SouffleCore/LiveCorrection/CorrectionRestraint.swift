import Foundation

/// Ce qu'une correction ne fait jamais, quoi que réponde le modèle : donner un ton de courrier à un message, finir une
/// phrase ou un mot que la personne est en train de taper. La consigne le demande aussi ; ici, c'est certain.
public enum CorrectionRestraint {
    private static let highSigns = "?!:;»"

    /// `stillTyping` : la réponse suit une pause. Sur demande, la personne a fini : son dernier mot est corrigé aussi.
    public static func apply(_ reply: CorrectionReply, to block: TextBlock, style: AppStyle,
                             stillTyping: Bool = true) -> CorrectionReply {
        guard reply.shouldCorrect else { return reply }
        let raw = CorrectionDiff(original: block.text, corrected: reply.corrected)
        guard raw.keepsLineBreaks, !raw.isRewrite else { return reply }
        let end = OpenEnd.keep(reply, of: block.text, stillTyping: stillTyping)
        let changes = CorrectionDiff(original: block.text, corrected: end.corrected).changes
        let kept = changes.compactMap { restrained($0, in: block.text as NSString, style: style) }
        return CorrectionFilter.reduced(end, to: kept, in: block)
    }

    /// Le changement sans ce que la personne n'a pas demandé ; nil s'il n'en reste rien.
    private static func restrained(_ change: TextEdit, in text: NSString, style: AppStyle) -> TextEdit? {
        let typed = text.substring(with: NSRange(change.utf16Range))
        var new = change.replacement
        if change.utf16Range.lowerBound == 0 { new = listMarker(of: typed, missingFrom: new) + new }
        if !style.startsWithCapitals, CorrectionAutomatic.startsSentence(text.substring(to: change.utf16Range.lowerBound)) {
            new = keepingSmallLetter(new, typed: typed)
        }
        let next = change.utf16Range.upperBound < text.length
            ? text.substring(with: NSRange(location: change.utf16Range.upperBound, length: 1)) : ""
        new = joiningHighSigns(new, next: next)
        return new == typed ? nil : TextEdit(utf16Range: change.utf16Range, replacement: new)
    }

    /// Les signes qui ouvrent la ligne (« - », « • ») et que la réponse a perdus. Remplacés par d'autres (« " » par « « »),
    /// ils ne sont pas perdus.
    private static func listMarker(of typed: String, missingFrom new: String) -> String {
        let marker = typed.prefix { !$0.isLetter && !$0.isNumber }
        let replaced = new.first { !$0.isWhitespace }.map { !$0.isLetter && !$0.isNumber } ?? false
        return marker.contains(where: { !$0.isWhitespace }) && !replaced ? String(marker) : ""
    }

    /// La minuscule tapée revient, sauf dans un mot qui a d'autres majuscules (« SNCF », « LinkedIn ») : c'est son
    /// orthographe, pas un début de phrase.
    private static func keepingSmallLetter(_ new: String, typed: String) -> String {
        guard let old = typed.first(where: \.isLetter), old.isLowercase,
              let index = new.firstIndex(where: \.isLetter), new[index].isUppercase else { return new }
        let after = new.index(after: index)
        guard !new[after...].prefix(while: { !$0.isWhitespace }).contains(where: \.isUppercase) else { return new }
        return new[..<index] + new[index].lowercased() + new[after...]
    }

    /// « dossier? » → « dossier ? » : l'espace ajouté est insécable, le signe ne passe pas seul à la ligne.
    private static func joiningHighSigns(_ new: String, next: String) -> String {
        let whole = Array(new + next)
        return String(new.indices.enumerated().map { offset, index in
            new[index] == " " && offset + 1 < whole.count && highSigns.contains(whole[offset + 1]) ? "\u{00A0}" : new[index]
        })
    }
}

/// La fin de la ligne reste ouverte : ni signe, ni mot ajouté, ni mot complété, et l'espace tapée au bout est rendue.
private enum OpenEnd {
    private static let endingSigns = Set(".?!…,;:")

    static func keep(_ reply: CorrectionReply, of line: String, stillTyping: Bool) -> CorrectionReply {
        let typed = trimmingSpaces(line)
        let closed = typed.last.map(endingSigns.contains) ?? false
        var new = trimmingEnd(reply.corrected, signs: !closed)
        new = trimmingEnd(droppingAddedWords(new, typed: typed), signs: !closed)
        let held = stillTyping && typed.count == line.count ? wordCompleted(in: new, typed: typed, described: reply.changes) : nil
        if let held { new = String(new.dropLast(held.completed.count)) + held.typed }
        return CorrectionReply(shouldCorrect: true, corrected: new + line.dropFirst(typed.count), changes: reply.changes,
                               holdsLastWord: held != nil)
    }

    /// Un mot de trop éloigne la réponse de ce qui a été tapé (« el » → « le projet ») ; une espace oubliée, non
    /// (« alafin » → « à la fin »).
    private static func droppingAddedWords(_ new: String, typed: String) -> String {
        let end = typed.utf16.count
        guard let last = CorrectionDiff(original: typed, corrected: new).changes.last, last.utf16Range.upperBound == end else { return new }
        let old = Array((typed as NSString).substring(with: NSRange(last.utf16Range)))
        var kept = last.replacement
        while let word = Token.split(kept).last(where: \.isWord) {
            let shorter = String(kept[..<word.text.startIndex])
            guard CorrectionDiff.editDistance(old, Array(shorter)) < CorrectionDiff.editDistance(old, Array(kept)) else { break }
            kept = shorter
        }
        return String(new.dropLast(last.replacement.count)) + kept
    }

    /// Le dernier mot, complété (« proj » → « projet »). Un accord (« voiture » → « voitures ») n'en est pas un : le modèle
    /// le dit.
    private static func wordCompleted(in new: String, typed: String,
                                      described: [CorrectionReply.Change]) -> (typed: Substring, completed: Substring)? {
        guard let old = Token.split(typed).last, old.isWord, let word = Token.split(new).last, word.isWord,
              word.text.count > old.text.count, word.text.lowercased().hasPrefix(old.text.lowercased()),
              CorrectionSpan.category(from: String(old.text), to: String(word.text), in: described) != "accord" else { return nil }
        return (old.text, word.text)
    }

    private static func trimmingEnd(_ text: String, signs: Bool) -> String {
        String(text.reversed().drop { $0.isWhitespace || signs && endingSigns.contains($0) }.reversed())
    }

    private static func trimmingSpaces(_ text: String) -> String { trimmingEnd(text, signs: false) }
}

public extension AppStyle {
    /// Un courrier ou un document commence ses phrases par une majuscule. Ailleurs, ce que la personne a tapé décide.
    var startsWithCapitals: Bool { self == .mail || self == .document }
}
