import Foundation

/// Ce qu'une correction ne fait jamais, quoi que réponde le modèle : donner un ton de courrier à un message, finir une
/// phrase ou un mot que la personne est en train de taper. La consigne le demande aussi ; ici, c'est certain.
public enum CorrectionRestraint {
    private static let highSigns = "?!:;»"

    /// `stillTyping` : la réponse suit une pause. Sur demande, la personne a fini : son dernier mot est corrigé aussi.
    public static func apply(_ reply: CorrectionReply, to block: TextBlock, style: AppStyle,
                             stillTyping: Bool = true) -> CorrectionReply {
        guard reply.shouldCorrect else { return reply }
        // Les espaces du bout ne sont pas comparées : celles que la personne a tapées restent.
        let typed = trimmingSpaces(block.text), corrected = trimmingSpaces(reply.corrected)
        let diff = CorrectionDiff(original: typed, corrected: corrected)
        guard diff.keepsLineBreaks, !diff.isRewrite else { return reply }
        let lastWordOpen = stillTyping && typed.count == block.text.count
        var kept: [TextEdit] = []
        var holdsLastWord = false
        var shift = 0
        for change in diff.changes {
            let start = change.utf16Range.lowerBound + shift
            shift += change.replacement.utf16.count - change.utf16Range.count
            var change = change
            if change.utf16Range.upperBound == typed.utf16.count {
                switch OpenEnd.judge(change, of: typed, lastWordOpen: lastWordOpen, described: reply.changes) {
                case .keep(let edit): change = edit
                case .refuse(let isLastWord):
                    holdsLastWord = isLastWord
                    continue
                }
            }
            let place = Place(line: typed as NSString, after: (corrected as NSString).substring(from: start))
            if let change = restrained(change, at: place, style: style) { kept.append(change) }
        }
        return CorrectionFilter.reduced(CorrectionReply(shouldCorrect: true, corrected: corrected, changes: reply.changes,
                                                        holdsLastWord: holdsLastWord), to: kept, in: block)
    }

    /// Où tombe un changement : la ligne tapée, et la ligne corrigée à partir de lui.
    private struct Place {
        let line: NSString
        let after: String
    }

    /// Le changement sans ce que la personne n'a pas demandé ; nil s'il n'en reste rien.
    private static func restrained(_ change: TextEdit, at place: Place, style: AppStyle) -> TextEdit? {
        let typed = place.line.substring(with: NSRange(change.utf16Range))
        var new = change.replacement
        if !style.startsWithCapitals, CorrectionAutomatic.startsSentence(place.line.substring(to: change.utf16Range.lowerBound)) {
            new = keepingSmallLetter(new, typed: typed, corrected: place.after)
        }
        if change.utf16Range.lowerBound == 0 { new = listMarker(of: typed, missingFrom: new) + new }
        let next = change.utf16Range.upperBound < place.line.length
            ? place.line.substring(with: NSRange(location: change.utf16Range.upperBound, length: 1)) : ""
        new = joiningHighSigns(new, next: next)
        return new == typed ? nil : TextEdit(utf16Range: change.utf16Range, replacement: new)
    }

    /// Ce qui ouvre la ligne (« - », « • », « 1. ») et que la réponse a perdu. Remplacé par autre chose (« " » par « « »,
    /// « 2 choses » par « deux choses »), il ne l'est pas.
    private static func listMarker(of typed: String, missingFrom new: String) -> String {
        if let number = typed.firstMatch(of: /^\s*\d+[.)]\s+/) { return new.contains(/^\s*\d/) ? "" : String(number.output) }
        let marker = typed.prefix { !$0.isLetter && !$0.isNumber }
        let replaced = new.first { !$0.isWhitespace }.map { !$0.isLetter && !$0.isNumber } ?? false
        return marker.contains(where: { !$0.isWhitespace }) && !replaced ? String(marker) : ""
    }

    /// La minuscule tapée revient, sauf dans un mot qui a d'autres majuscules (« SNCF », « Jean-Pierre ») : c'est son
    /// orthographe, pas un début de phrase. `corrected` : la ligne corrigée, pour voir le mot jusqu'au bout.
    private static func keepingSmallLetter(_ new: String, typed: String, corrected: String) -> String {
        guard let old = typed.first(where: \.isLetter), old.isLowercase,
              let index = new.firstIndex(where: \.isLetter), new[index].isUppercase else { return new }
        let word = corrected.drop { !$0.isLetter }.dropFirst().prefix { !$0.isWhitespace }
        guard !word.contains(where: \.isUppercase) else { return new }
        return new[..<index] + new[index].lowercased() + new[new.index(after: index)...]
    }

    /// « dossier? » → « dossier ? » : l'espace ajouté est insécable, le signe ne passe pas seul à la ligne.
    private static func joiningHighSigns(_ new: String, next: String) -> String {
        let whole = Array(new + next)
        return String(new.indices.enumerated().map { offset, index in
            new[index] == " " && offset + 1 < whole.count && highSigns.contains(whole[offset + 1]) ? "\u{00A0}" : new[index]
        })
    }
}

/// La fin de la ligne reste ouverte : ni signe, ni mot ajouté, ni mot complété. Un changement y est gardé ou refusé en
/// entier : en couper une partie écrirait une ligne que ni la personne ni le modèle n'ont écrite.
private enum OpenEnd {
    enum Verdict {
        case keep(TextEdit)
        /// `lastWord` : c'est le dernier mot qui attend, pas un simple ajout.
        case refuse(lastWord: Bool)
    }

    static func judge(_ change: TextEdit, of line: String, lastWordOpen: Bool, described: [CorrectionReply.Change]) -> Verdict {
        let typed = (line as NSString).substring(with: NSRange(change.utf16Range))
        guard typed.contains(where: { !$0.isWhitespace }) else { return .refuse(lastWord: false) }
        guard typed.last.map(isLetter) ?? false else { return .keep(change) }
        // Le signe ajouté derrière un mot corrigé (« plasse » → « place. ») est un ajout à part.
        let new = String(change.replacement.reversed().drop { !isLetter($0) }.reversed())
        guard !new.isEmpty || change.replacement.isEmpty else { return .refuse(lastWord: true) }
        if bringsAnotherWord(new, typed: typed) { return .refuse(lastWord: true) }
        if lastWordOpen, prolongs(new, typed: typed, described: described) { return .refuse(lastWord: true) }
        return .keep(TextEdit(utf16Range: change.utf16Range, replacement: new))
    }

    /// Un mot de trop éloigne la réponse de ce qui a été tapé (« el » → « le projet ») ; une espace oubliée, non
    /// (« alafin » → « à la fin »).
    private static func bringsAnotherWord(_ new: String, typed: String) -> Bool {
        let words = new.split(whereSeparator: \.isWhitespace)
        guard words.count > typed.split(whereSeparator: \.isWhitespace).count else { return false }
        let old = letters(typed)
        return CorrectionDiff.editDistance(old, letters(words.dropLast().joined())) < CorrectionDiff.editDistance(old, letters(new))
    }

    /// Ce qui a été tapé, puis d'autres lettres (« reu » → « réunion ») : la personne est peut-être en train de les taper.
    /// Une seule lettre d'accord (« voiture » → « voitures ») ne finit pas un mot.
    private static func prolongs(_ new: String, typed: String, described: [CorrectionReply.Change]) -> Bool {
        let old = letters(typed), all = letters(new)
        guard all.count > old.count, all.starts(with: old) else { return false }
        return all.count > old.count + 1 || CorrectionSpan.category(from: typed, to: new, in: described) != "accord"
    }

    private static func letters(_ text: String) -> [Character] {
        Array(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter(isLetter))
    }

    private static func isLetter(_ character: Character) -> Bool { character.isLetter || character.isNumber }
}

private func trimmingSpaces(_ text: String) -> String {
    String(text.reversed().drop(while: \.isWhitespace).reversed())
}

public extension AppStyle {
    /// Un courrier ou un document commence ses phrases par une majuscule. Ailleurs, ce que la personne a tapé décide.
    var startsWithCapitals: Bool { self == .mail || self == .document }
}
