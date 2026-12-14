import Foundation

/// Les notes de l'utilisateur dans l'éditeur : le texte, avec les signes de liste de `NoteLine`, et ses morceaux en gras et
/// en italique. Elles se gardent en Markdown (`markdown`), relu à l'identique ; « Copier » donne `sharedText`, que Notion,
/// Slack ou un mail comprennent.
public struct RichNotes: Equatable, Sendable {
    public var text: String
    /// En UTF-16, sans chevauchement, dans l'ordre.
    public var bold: [Range<Int>]
    public var italic: [Range<Int>]

    public init(text: String, bold: [Range<Int>] = [], italic: [Range<Int>] = []) {
        (self.text, self.bold, self.italic) = (text, bold, italic)
    }

    // MARK: - Lire

    public enum Origin: Sendable {
        /// Écrit par `markdown` : une barre inverse protège le signe qui la suit.
        case souffle
        /// Un texte d'ailleurs : ses barres inverses sont à lui (« C:\\.config »), et une étoile entre deux lettres ou deux
        /// chiffres est une étoile (« 2*3*4 »).
        case elsewhere
    }

    /// `startsInLine` : collé au milieu d'une ligne, le premier morceau n'est pas une nouvelle ligne de liste.
    public init(markdown: String, startsInLine: Bool = false, from origin: Origin = .souffle) {
        self.init(text: "")
        var lines: [NoteLine] = []
        // Toutes les fins de ligne (« \r » seul compris) : le texte de l'éditeur ne connaît que « \n ».
        for (index, line) in markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let (read, rest) = index == 0 && startsInLine ? (NoteLine(kind: .plain), line) : Self.start(of: line, after: lines)
            lines.append(read)
            text += (index == 0 ? "" : "\n") + read.prefix
            append(inline: rest, from: origin)
        }
    }

    /// Le genre d'une ligne Markdown, et ce qui suit sa marque. Un nombre qui ne suit pas la liste (« 2026. ») est du texte.
    private static func start(of line: Substring, after lines: [NoteLine]) -> (NoteLine, Substring) {
        let margin = line.prefix { $0 == " " || $0 == "\t" }
        let level = margin.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
        let rest = line.dropFirst(margin.count)
        if let mark = ["- ", "* ", "+ ", "• "].first(where: rest.hasPrefix) {
            let after = rest.dropFirst(mark.count)
            for (box, done) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where after.hasPrefix(box) {
                return (NoteLine(kind: .task(done: done), level: level), after.dropFirst(box.count))
            }
            return (NoteLine(kind: .bullet, level: level), after)
        }
        let digits = rest.prefix(while: \.isWholeNumber)
        let after = rest.dropFirst(digits.count)
        if let number = Int(digits), after.hasPrefix(". ") || after.hasPrefix(") ") {
            let read = NoteLine(kind: .number, level: level)
            if number == 1 || number == NoteLine.number(ofLine: lines.count, in: lines + [read]) { return (read, after.dropFirst(2)) }
        }
        return (NoteLine(kind: .plain), line)
    }

    private enum Piece {
        case text(String)
        /// Une suite d'étoiles : une pour l'italique, deux pour le gras, trois pour les deux.
        case stars(Int, opens: Bool, closes: Bool)
    }

    private mutating func append(inline line: Substring, from origin: Origin) {
        var pieces = Self.pieces(of: line, from: origin)
        let bold = Self.pairs(of: 2, in: &pieces), italic = Self.pairs(of: 1, in: &pieces)
        var starts = (bold: 0, italic: 0)
        for (index, piece) in pieces.enumerated() {
            let here = text.utf16.count
            switch piece {
            case .text(let words): text += words
            case .stars(let left, _, _):
                // Ce qui n'a pas trouvé sa paire est du texte.
                if bold.closes.contains(index) { self.bold.append(starts.bold..<here) }
                if italic.closes.contains(index) { self.italic.append(starts.italic..<here) }
                text += String(repeating: "*", count: left)
                if bold.opens.contains(index) { starts.bold = text.utf16.count }
                if italic.opens.contains(index) { starts.italic = text.utf16.count }
            }
        }
    }

    private static func pieces(of line: Substring, from origin: Origin) -> [Piece] {
        var pieces: [Piece] = []
        var words = ""
        var previous: Character = " "
        var rest = line
        while let first = rest.first {
            if origin == .souffle, first == "\\", let escaped = rest.dropFirst().first, escapable.contains(escaped) {
                words.append(escaped)
                previous = escaped
                rest = rest.dropFirst(2)
            } else if first == "*" {
                let count = rest.prefix { $0 == "*" }.count
                rest = rest.dropFirst(count)
                let isInWord = origin == .elsewhere && (previous.isLetter || previous.isNumber) && rest.first.map { $0.isLetter || $0.isNumber } == true
                if count <= 3, !isInWord {
                    pieces += [.text(words), .stars(count, opens: rest.first.map { !$0.isWhitespace } ?? false, closes: !previous.isWhitespace)]
                    words = ""
                } else {
                    words += String(repeating: "*", count: count)
                }
                previous = "*"
            } else {
                words.append(first)
                previous = first
                rest = rest.dropFirst()
            }
        }
        return pieces + [.text(words)]
    }

    /// Les suites d'étoiles qui ouvrent et ferment un style, `width` étoiles chacune, retirées de celles qui restent.
    private static func pairs(of width: Int, in pieces: inout [Piece]) -> (opens: Set<Int>, closes: Set<Int>) {
        var opens = Set<Int>(), closes = Set<Int>()
        var open: Int?
        for index in pieces.indices {
            guard case .stars(let count, let canOpen, let canClose) = pieces[index], count == 3 || count == width else { continue }
            if let start = open, canClose {
                opens.insert(start)
                closes.insert(index)
                open = nil
            } else if open == nil, canOpen {
                open = index
            }
        }
        for index in opens.union(closes) {
            if case .stars(let count, let canOpen, let canClose) = pieces[index] {
                pieces[index] = .stars(count - width, opens: canOpen, closes: canClose)
            }
        }
        return (opens, closes)
    }

    // MARK: - Écrire

    private static let escapable: Set<Character> = ["\\", "*", "-", "+", "•", ".", ")", "["]

    public var markdown: String { written(escaped: true) }

    /// Pour une autre app : le même Markdown, sans barre inverse ajoutée devant ce que la personne a tapé.
    public var sharedText: String { written(escaped: false) }

    private func written(escaped: Bool) -> String {
        render { line, number in
            let margin = String(repeating: "  ", count: line.level)
            return switch line.kind {
            case .plain: ""
            case .bullet: margin + "- "
            case .number: "\(margin)\(number). "
            case .task(let done): margin + (done ? "- [x] " : "- [ ] ")
            }
        } content: { content, start, kind in
            let words = marked(content, from: start, escaped: escaped)
            guard escaped else { return words }
            if kind == .bullet, words.hasPrefix("[") { return "\\" + words } // sinon, relue, une case à cocher
            return kind == .plain ? Self.escapingStart(of: words) : words
        }
    }

    /// Sans mise en forme, pour la recherche.
    public static func plainText(_ markdown: String) -> String {
        RichNotes(markdown: markdown).render { line, number in
            line.kind == .number ? "\(number). " : line.kind.mark.map { $0 + " " } ?? ""
        } content: { content, _, _ in content }
    }

    private func render(prefix: (NoteLine, Int) -> String, content: (String, Int, NoteLine.Kind) -> String) -> String {
        let source = text.components(separatedBy: "\n")
        let lines = source.map { NoteLine(reading: $0) }
        var start = 0
        return source.indices.map { index in
            defer { start += source[index].utf16.count + 1 }
            let line = lines[index]
            let number = line.kind == .number ? NoteLine.number(ofLine: index, in: lines) : 0
            return prefix(line, number)
                + content((source[index] as NSString).substring(from: line.prefixLength), start + line.prefixLength, line.kind)
        }.joined(separator: "\n")
    }

    /// Le texte d'une ligne avec ses étoiles. Un style ne commence ni ne finit sur une espace : relu, il serait perdu.
    private func marked(_ content: String, from start: Int, escaped: Bool) -> String {
        let characters = Array(content)
        let offsets = characters.reduce(into: [start]) { $0.append($0[$0.count - 1] + String($1).utf16.count) }
        func styled(_ ranges: [Range<Int>]) -> [Bool] {
            var flags = characters.indices.map { index in ranges.contains { $0.contains(offsets[index]) } }
            for index in flags.indices where characters[index].isWhitespace && (index == 0 || !flags[index - 1]) { flags[index] = false }
            for index in flags.indices.reversed() where characters[index].isWhitespace && (index == flags.count - 1 || !flags[index + 1]) {
                flags[index] = false
            }
            return flags
        }
        let bold = styled(self.bold), italic = styled(self.italic)
        var markdown = ""
        for index in 0...characters.count {
            func changes(_ flags: [Bool]) -> Bool {
                (index > 0 && flags[index - 1]) != (index < flags.count && flags[index])
            }
            markdown += String(repeating: "*", count: (changes(bold) ? 2 : 0) + (changes(italic) ? 1 : 0))
            guard index < characters.count else { break }
            if escaped, characters[index] == "*" || characters[index] == "\\" { markdown += "\\" }
            markdown.append(characters[index])
        }
        return markdown
    }

    /// Une ligne de texte qui ressemble à une ligne de liste garde son sens.
    private static func escapingStart(of line: String) -> String {
        guard start(of: line[...], after: []).0.kind != .plain || line.drop(while: \.isWhitespace).first?.isWholeNumber == true else { return line }
        let margin = line.prefix(while: \.isWhitespace)
        let digits = line.dropFirst(margin.count).prefix(while: \.isWholeNumber)
        let rest = line.dropFirst(margin.count + digits.count)
        guard digits.isEmpty || rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return line }
        return margin + digits + "\\" + rest
    }
}
