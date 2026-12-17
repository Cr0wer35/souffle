import Foundation

/// La réponse de Claude, lue en titres, en paragraphes et en puces, avec son objet quand c'est un mail ; `text` est ce que
/// « Copier » copie. Une réponse encore en train de s'écrire ne montre pas les signes dont la suite n'est pas arrivée :
/// rien n'apparaît pour disparaître aussitôt.
public struct MeetingAnswer: Equatable, Sendable {
    public enum Block: Equatable, Sendable {
        case heading(String)
        case paragraph(String)
        case bullet(String)
    }

    /// L'objet du mail ; nil pour toute autre réponse.
    public let subject: String?
    public let blocks: [Block]

    private static let bulletMarks = ["- ", "• ", "* "]
    private static let headingMarks = ["# ", "## ", "### "]

    public init(_ reply: String, isWriting: Bool = false) {
        // Du gras malgré la consigne : les étoiles ne se montrent pas.
        var lines = reply.replacingOccurrences(of: "**", with: "").split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let lastIsOpen = isWriting && reply.last?.isNewline == false
        if lastIsOpen, let last = lines.last {
            lines[lines.count - 1] = Self.shownSoFar(last)
            if lines.last?.isEmpty == true { lines.removeLast() }
        }
        subject = lines.first.flatMap(Self.subject)
        if subject != nil {
            lines.removeFirst()
        } else if lastIsOpen, lines.count == 1, "Objet".hasPrefix(Self.compact(lines[0])) {
            lines.removeFirst()
        }
        blocks = lines.map { line in
            for mark in Self.bulletMarks where line.hasPrefix(mark) {
                return .bullet(Typography.french(line.dropFirst(mark.count).trimmingCharacters(in: .whitespaces)))
            }
            for mark in Self.headingMarks where line.hasPrefix(mark) {
                return .heading(Typography.french(line.dropFirst(mark.count).trimmingCharacters(in: .whitespaces)))
            }
            return .paragraph(Typography.french(line))
        }
    }

    public var isEmpty: Bool { subject == nil && blocks.isEmpty }

    public var text: String {
        var text = subject.map { "Objet\u{00A0}: \($0)" } ?? ""
        // Une puce suit sans ligne vide une autre puce ou son titre.
        var opensList = false
        for block in blocks {
            switch block {
            case .heading(let line):
                text += (text.isEmpty ? "" : "\n\n") + line
                opensList = true
            case .paragraph(let line):
                text += (text.isEmpty ? "" : "\n\n") + line
                opensList = false
            case .bullet(let line):
                text += (text.isEmpty ? "" : opensList ? "\n" : "\n\n") + "- " + line
                opensList = true
            }
        }
        return text
    }

    /// La dernière ligne reçue, sans un début de puce ou de titre, ni une étoile dont la jumelle arrive peut-être.
    private static func shownSoFar(_ line: String) -> String {
        let line = line.hasSuffix("*") ? line.dropLast().trimmingCharacters(in: .whitespaces) : line
        return ["-", "•", "#", "##", "###"].contains(line) ? "" : line
    }

    /// « Objet : Lancement » → « Lancement ».
    private static func subject(_ line: String) -> String? {
        guard line.hasPrefix("Objet"), let colon = line.firstIndex(of: ":"),
              compact(String(line[..<colon])) == "Objet" else { return nil }
        return Typography.french(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }

    private static func compact(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " \u{00A0}\u{202F}"))
    }
}
