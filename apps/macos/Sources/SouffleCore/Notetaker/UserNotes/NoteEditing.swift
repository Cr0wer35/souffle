import Foundation

/// Ce qu'une touche ou un bouton change dans les notes : des morceaux remplacés, dans l'ordre du texte, et la sélection
/// après. Rien d'autre du texte n'est réécrit, pour que la mise en forme et l'annulation suivent.
public struct NoteChange: Equatable, Sendable {
    public struct Edit: Equatable, Sendable {
        public var range: NSRange
        public var replacement: String

        var growth: Int { replacement.utf16.count - range.length }
    }

    public var edits: [Edit]
    public var selection: NSRange

    init?(_ edits: [Edit], selection: NSRange) {
        guard !edits.isEmpty else { return nil }
        (self.edits, self.selection) = (edits, selection)
    }

    /// La sélection suit le texte qu'elle tenait.
    init?(_ edits: [Edit], keeping selection: NSRange) {
        func moved(_ location: Int) -> Int {
            edits.reduce(location) { place, edit in
                if edit.range.upperBound <= location { return place + edit.growth }
                // Dans le morceau remplacé : à sa fin.
                return edit.range.location < location ? place + edit.range.upperBound - location + edit.growth : place
            }
        }
        let start = moved(selection.location)
        self.init(edits, selection: NSRange(location: start, length: moved(selection.upperBound) - start))
    }
}

/// Les gestes d'une liste, comme dans Notion. Chaque fonction rend nil quand la touche garde son effet habituel.
public struct NoteEditing {
    private let text: NSString

    public init(_ text: String) { self.text = text as NSString }

    /// Une ligne : ce qu'elle est, et où elle se trouve, sans son retour à la ligne.
    private struct Placed {
        let line: NoteLine
        let range: NSRange
        /// Là où commence la ligne suivante.
        let next: Int
        var contentStart: Int { range.location + line.prefixLength }
        var isEmpty: Bool { contentStart >= range.upperBound }
        var prefixRange: NSRange { NSRange(location: range.location, length: line.prefixLength) }
    }

    private func placed(at location: Int) -> Placed {
        var (start, end, contentsEnd) = (0, 0, 0)
        text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: min(location, text.length), length: 0))
        let range = NSRange(location: start, length: contentsEnd - start)
        return Placed(line: NoteLine(reading: text.substring(with: range)), range: range, next: end)
    }

    private func lines(in selection: NSRange) -> [Placed] {
        var found = [placed(at: selection.location)]
        while let last = found.last, last.range.upperBound < selection.upperBound, last.next > last.range.upperBound { found.append(placed(at: last.next)) }
        return found
    }

    public func line(at location: Int) -> NoteLine { placed(at: location).line }

    // MARK: - Touches

    /// Retour : une ligne de liste ouvre la suivante ; vide, elle remonte d'un cran, puis quitte la liste.
    public func newline(_ selection: NSRange) -> NoteChange? {
        let here = placed(at: selection.location)
        guard here.line.kind != .plain, selection.location >= here.contentStart else { return nil }
        if here.isEmpty, selection.length == 0 { return shallower(here, keeping: selection) }
        let opened = "\n" + here.line.next.prefix
        return NoteChange([.init(range: selection, replacement: opened)],
                          selection: NSRange(location: selection.location + opened.utf16.count, length: 0))
    }

    /// Effacer, au début du texte d'une ligne de liste : d'abord le niveau, puis le signe.
    public func backspace(_ selection: NSRange) -> NoteChange? {
        let here = placed(at: selection.location)
        guard selection.length == 0, here.line.kind != .plain, selection.location == here.contentStart else { return nil }
        return shallower(here, keeping: selection)
    }

    /// Effacer vers l'avant, en fin de ligne : la ligne suivante remonte sans son signe.
    public func deleteForward(_ selection: NSRange) -> NoteChange? {
        let here = placed(at: selection.location)
        guard selection.length == 0, selection.location == here.range.upperBound, here.range.upperBound < text.length else { return nil }
        let next = placed(at: here.next)
        guard next.line.kind != .plain else { return nil }
        return NoteChange([.init(range: NSRange(location: selection.location, length: next.contentStart - selection.location), replacement: "")],
                          selection: selection)
    }

    /// Espace après « - », « [] », « 1. » en début de ligne : la ligne devient une ligne de liste. Vaut aussi dans une puce,
    /// pour en faire une case.
    public func space(_ selection: NSRange) -> NoteChange? {
        let here = placed(at: selection.location)
        guard selection.length == 0, selection.location > here.contentStart else { return nil }
        let typed = text.substring(with: NSRange(location: here.contentStart, length: selection.location - here.contentStart))
        guard let kind = Self.typed[typed], kind != here.line.kind else { return nil }
        let range = NSRange(location: here.range.location, length: selection.location - here.range.location)
        let prefix = NoteLine(kind: kind, level: here.line.level).prefix
        return NoteChange([.init(range: range, replacement: prefix)],
                          selection: NSRange(location: range.location + prefix.utf16.count, length: 0))
    }

    private static let typed: [String: NoteLine.Kind] = [
        "-": .bullet, "*": .bullet, "•": .bullet, "1.": .number, "1)": .number,
        "[]": .task(done: false), "[ ]": .task(done: false), "[x]": .task(done: true),
    ]

    /// Tab et ⇧Tab. nil hors d'une liste.
    public func indent(by step: Int, _ selection: NSRange) -> NoteChange? {
        let listed = lines(in: selection).filter { $0.line.kind != .plain }
        return NoteChange(listed.compactMap { replacing($0, with: NoteLine(kind: $0.line.kind, level: $0.line.level + step)) }, keeping: selection)
    }

    private func shallower(_ here: Placed, keeping selection: NSRange) -> NoteChange? {
        let line = here.line.level > 0 ? NoteLine(kind: here.line.kind, level: here.line.level - 1) : NoteLine(kind: .plain)
        return NoteChange([replacing(here, with: line)].compactMap { $0 }, keeping: selection)
    }

    private func replacing(_ here: Placed, with line: NoteLine) -> NoteChange.Edit? {
        line == here.line ? nil : .init(range: here.prefixRange, replacement: line.prefix)
    }

    // MARK: - Boutons et souris

    /// Les lignes sélectionnées deviennent de ce genre ; si elles le sont déjà toutes, du texte simple.
    public func toggle(_ kind: NoteLine.Kind, _ selection: NSRange) -> NoteChange? {
        let all = lines(in: selection)
        let chosen = all.count == 1 ? all : all.filter { !$0.isEmpty }
        let isOn = chosen.allSatisfy { $0.line.kind == kind || ($0.line.kind.isTask && kind.isTask) }
        return NoteChange(chosen.compactMap { replacing($0, with: NoteLine(kind: isOn ? .plain : kind, level: $0.line.level)) }, keeping: selection)
    }

    /// ⌘↩ : coche la case de la ligne où est le curseur.
    public func tickLine(at selection: NSRange) -> NoteChange? {
        tick(at: placed(at: selection.location).range.location, keeping: selection)
    }

    /// Coche ou décoche la case de la ligne.
    public func tick(at location: Int, keeping selection: NSRange) -> NoteChange? {
        let here = placed(at: location)
        guard case .task(let done) = here.line.kind else { return nil }
        return NoteChange([replacing(here, with: NoteLine(kind: .task(done: !done), level: here.line.level))].compactMap { $0 }, keeping: selection)
    }

    /// Le curseur ne s'arrête jamais dans le signe d'une ligne. En reculant depuis son texte, il passe à la ligne d'avant.
    public func selection(_ proposed: NSRange, from old: NSRange) -> NSRange {
        if proposed.length == 0 {
            let here = placed(at: proposed.location)
            guard proposed.location < here.contentStart else { return proposed }
            let stepsBack = old.length == 0 && old.location == here.contentStart && proposed.location == here.contentStart - 1
            return NSRange(location: stepsBack && here.range.location > 0 ? here.range.location - 1 : here.contentStart, length: 0)
        }
        let first = placed(at: proposed.location), last = placed(at: proposed.upperBound)
        let start = proposed.location > first.range.location && proposed.location < first.contentStart ? first.range.location : proposed.location
        let end = proposed.upperBound > last.range.location && proposed.upperBound < last.contentStart ? last.contentStart : proposed.upperBound
        return NSRange(location: start, length: end - start)
    }
}
