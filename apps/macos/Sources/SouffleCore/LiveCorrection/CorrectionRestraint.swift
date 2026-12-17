import Foundation

/// Ce qu'une correction ne fait jamais, quoi que réponde le modèle : donner un ton de courrier à un message, finir une
/// phrase ou un mot que la personne est en train de taper. La consigne le demande aussi ; ici, c'est certain.
public enum CorrectionRestraint {
    private static let highSigns = "?!:;»"
    private static let finalMarks = ".?!…"
    /// Ces mots en annoncent un autre : derrière eux, une phrase n'est pas finie, quoi qu'en dise le modèle.
    private static let openWords: Set<Substring> = [
        "que", "qu", "de", "d", "du", "des", "le", "la", "les", "l", "un", "une", "et", "ou", "à", "au", "aux", "avec", "dans", "sur",
        "pour", "par", "chez", "ce", "cet", "cette", "ces", "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "notre", "votre",
        "nos", "vos", "si", "parce", "comme", "mais", "donc", "dès", "the", "a", "an", "of", "to", "and", "or", "with", "from", "that",
    ]

    /// `stillTyping` : la réponse suit une pause. Sur demande, la personne a fini : son dernier mot est corrigé aussi.
    public static func apply(_ reply: CorrectionReply, to block: TextBlock, style: AppStyle,
                             extras: CorrectionExtras = [], stillTyping: Bool = true) -> CorrectionReply {
        guard reply.shouldCorrect else { return reply }
        // Les espaces du bout ne sont pas comparées : celles que la personne a tapées restent.
        let typed = trimmingSpaces(block.text), corrected = trimmingSpaces(reply.corrected)
        let whole = corrected + block.text.dropFirst(typed.count)
        let raw = CorrectionDiff(original: block.text, corrected: whole)
        // Telle quelle : la machine, qui compare les mêmes lignes, la refuse.
        guard raw.keepsLineBreaks, !raw.isRewrite else {
            return CorrectionReply(shouldCorrect: true, corrected: whole, changes: reply.changes)
        }
        let words = WordCount(typed: typed, corrected: corrected)
        let capitals = style.startsWithCapitals || extras.contains(.punctuation)
        var choice = Choice()
        for (change, place) in changes(from: typed, to: corrected) {
            guard change.utf16Range.upperBound == typed.utf16.count else {
                choice.keep(restrained(change, at: place, capitals: capitals))
                continue
            }
            switch OpenEnd.judge(change, of: typed, lastWordOpen: stillTyping && typed.count == block.text.count,
                                 words: words, described: reply.changes) {
            case .keep(let edit): choice.keep(restrained(edit, at: place, capitals: capitals))
            case .refuse(let isLastWord): choice.refuseEnd(change, at: place, holdsLastWord: isLastWord)
            }
        }
        if !words.allow(CorrectionFilter.rebuild(typed, keeping: choice.kept)) {
            // Déplacé jusqu'au bout, ou depuis le bout : la fin n'apporte rien de nouveau, elle va avec le reste.
            if let (change, place) = choice.refusedEnd,
               let moved = [change, OpenEnd.withoutSigns(change)].first(where: { words.wereTyped($0.replacement) }) {
                choice.keep(restrained(moved, at: place, capitals: capitals))
                choice.holdsLastWord = false
            }
            if !words.allow(CorrectionFilter.rebuild(typed, keeping: choice.kept)) { choice = Choice(holdsLastWord: true) }
        }
        // Seul, à chaque pause d'une phrase qui se tient déjà, il serait proposé sans cesse.
        if extras.contains(.punctuation), !choice.holdsLastWord, !stillTyping || !choice.kept.isEmpty {
            choice.end(with: finalMark(of: corrected, behind: CorrectionFilter.rebuild(typed, keeping: choice.kept)),
                       at: typed.utf16.count)
        }
        return CorrectionFilter.reduced(CorrectionReply(shouldCorrect: true, corrected: corrected, changes: reply.changes,
                                                        holdsLastWord: choice.holdsLastWord), to: choice.kept, in: block)
    }

    /// Les changements gardés, et celui de la fin de la ligne s'il est refusé.
    private struct Choice {
        private(set) var kept: [TextEdit] = []
        private(set) var refusedEnd: (change: TextEdit, place: Place)?
        var holdsLastWord = false

        init(holdsLastWord: Bool = false) { self.holdsLastWord = holdsLastWord }

        mutating func keep(_ change: TextEdit?) { if let change { kept.append(change) } }

        mutating func refuseEnd(_ change: TextEdit, at place: Place, holdsLastWord: Bool) {
            (refusedEnd, self.holdsLastWord) = ((change, place), holdsLastWord)
        }

        /// `length` : la fin de la ligne tapée.
        mutating func end(with mark: String, at length: Int) {
            guard !mark.isEmpty else { return }
            if let last = kept.last, last.utf16Range.upperBound == length {
                kept[kept.count - 1] = TextEdit(utf16Range: last.utf16Range, replacement: last.replacement + mark)
            } else {
                kept.append(TextEdit(utf16Range: length..<length, replacement: mark))
            }
        }
    }

    /// Le signe qui finit la réponse (« . », «  ? »), si `line` finit bien sur le même mot qu'elle : derrière un mot que le
    /// modèle a ajouté ou complété, la phrase n'était pas finie.
    private static func finalMark(of corrected: String, behind line: String) -> String {
        let unmarked = trimmingSpaces(String(corrected.reversed().drop { finalMarks.contains($0) }.reversed()))
        guard unmarked.count < corrected.count, let last = Token.split(line).last, last.isWord,
              Token.split(unmarked).last?.text.lowercased() == last.text.lowercased(),
              !openWords.contains(Substring(last.text.lowercased())) else { return "" }
        return joiningHighSigns(String(corrected.dropFirst(unmarked.count)), next: "")
    }

    /// Chaque changement et l'endroit où il tombe ; aucun pour une réécriture.
    private static func changes(from typed: String, to corrected: String) -> [(TextEdit, Place)] {
        let diff = CorrectionDiff(original: typed, corrected: corrected)
        guard !diff.isRewrite else { return [] }
        var shift = 0
        return diff.changes.map { change in
            let place = Place(line: typed as NSString,
                              after: (corrected as NSString).substring(from: change.utf16Range.lowerBound + shift))
            shift += change.replacement.utf16.count - change.utf16Range.count
            return (change, place)
        }
    }

    /// Où tombe un changement : la ligne tapée, et la ligne corrigée à partir de lui.
    private struct Place {
        let line: NSString
        let after: String
    }

    /// Le changement sans ce que la personne n'a pas demandé ; nil s'il n'en reste rien.
    private static func restrained(_ change: TextEdit, at place: Place, capitals: Bool) -> TextEdit? {
        let typed = place.line.substring(with: NSRange(change.utf16Range))
        var new = change.replacement
        if !capitals, CorrectionAutomatic.startsSentence(place.line.substring(to: change.utf16Range.lowerBound)) {
            new = keepingSmallLetter(new, typed: typed, in: place)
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
    /// orthographe, pas un début de phrase. Devant la phrase, un mot ajouté (« faut pas » → « il ne faut pas ») prend la
    /// minuscule de celui qu'il précède ; un nom venu de plus loin dans la ligne garde sa majuscule.
    private static func keepingSmallLetter(_ new: String, typed: String, in place: Place) -> String {
        let isAdded = !typed.contains { !$0.isWhitespace }
        let start = isAdded ? String(place.after.dropFirst(new.count)) : typed
        guard let old = start.first(where: \.isLetter), old.isLowercase,
              let index = new.firstIndex(where: \.isLetter), new[index].isUppercase else { return new }
        let word = place.after.drop { !$0.isLetter }.prefix { !$0.isWhitespace }
        guard !word.dropFirst().contains(where: \.isUppercase) else { return new }
        if isAdded, let first = Token.split(new).first(where: \.isWord)?.text,
           Token.split(place.line as String).contains(where: { $0.text == first }) { return new }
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

    private static let signs = Set(".?!…,;:»\")]}”")
    private static let apostrophes = Set("'’")

    static func judge(_ change: TextEdit, of line: String, lastWordOpen: Bool, words: WordCount,
                      described: [CorrectionReply.Change]) -> Verdict {
        let typed = (line as NSString).substring(with: NSRange(change.utf16Range))
        guard let last = typed.last, typed.contains(where: { !$0.isWhitespace }) else { return .refuse(lastWord: false) }
        let edit = withoutSigns(change)
        guard typed.contains(where: isLetter) else {
            return edit.replacement.contains(where: isLetter) ? .refuse(lastWord: true) : .keep(change)
        }
        let opensWord = apostrophes.contains(last)
        guard isLetter(last) || opensWord else { return .keep(change) }
        if edit.replacement.isEmpty, !change.replacement.isEmpty { return .refuse(lastWord: true) }
        if words.adds(edit.replacement, inPlaceOf: typed) || bringsAnotherWord(edit.replacement, typed: typed) { return .refuse(lastWord: true) }
        if lastWordOpen || opensWord, prolongs(edit.replacement, typed: typed, described: described) { return .refuse(lastWord: true) }
        return .keep(edit)
    }

    /// Le signe ajouté derrière un mot corrigé (« plasse » → « place. ») est un ajout à part ; « % » et « € » sont des mots.
    static func withoutSigns(_ change: TextEdit) -> TextEdit {
        let new = String(change.replacement.reversed().drop { $0.isWhitespace || signs.contains($0) }.reversed())
        return TextEdit(utf16Range: change.utf16Range, replacement: new)
    }

    /// Un mot de trop éloigne la réponse de ce qui a été tapé (« el » → « le projet ») ; une espace oubliée, non
    /// (« alafin » → « à la fin »).
    private static func bringsAnotherWord(_ new: String, typed: String) -> Bool {
        let words = new.split(whereSeparator: \.isWhitespace)
        guard let last = words.last, words.count > typed.split(whereSeparator: \.isWhitespace).count else { return false }
        if letters(String(last)).isEmpty { return true }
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
