import AppKit
import SouffleCore

extension NSAttributedString.Key {
    /// Ce que l'utilisateur a voulu ; la police, la couleur et les retraits en découlent (`RichNotesStyle`).
    static let noteBold = Self("SouffleNoteBold")
    static let noteItalic = Self("SouffleNoteItalic")
}

/// L'apparence d'un texte de notes. Les signes de liste sont transparents : `RichNotesTextView` les dessine à leur place.
struct RichNotesStyle {
    /// Largeur d'un niveau : le signe, puis le texte.
    static let step: CGFloat = 26

    let size: CGFloat

    func attributes(of line: NoteLine, bold: Bool = false, italic: Bool = false) -> [NSAttributedString.Key: Any] {
        let isDone = line.kind == .task(done: true)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: AppFont.nsFont(size, bold: bold), .paragraphStyle: paragraph(line),
            .foregroundColor: NSColor(isDone ? Theme.secondaryText : Theme.ink),
        ]
        if bold { attributes[.noteBold] = true }
        // Inter embarquée n'a pas d'italique : on la penche.
        if italic { (attributes[.noteItalic], attributes[.obliqueness]) = (true, 0.18) }
        if isDone {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attributes[.strikethroughColor] = NSColor(Theme.muted)
        }
        return attributes
    }

    private func paragraph(_ line: NoteLine) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        paragraph.paragraphSpacing = 4
        paragraph.tabStops = []
        paragraph.defaultTabInterval = Self.step
        if line.kind != .plain { paragraph.headIndent = CGFloat(line.level + 1) * Self.step }
        return paragraph
    }

    func attributed(_ notes: RichNotes) -> NSMutableAttributedString {
        let text = NSMutableAttributedString(string: notes.text)
        for range in notes.bold { text.addAttribute(.noteBold, value: true, range: NSRange(range)) }
        for range in notes.italic { text.addAttribute(.noteItalic, value: true, range: NSRange(range)) }
        apply(to: text, in: NSRange(location: 0, length: text.length))
        return text
    }

    /// Refait l'apparence des lignes touchées.
    func apply(to text: NSMutableAttributedString, in range: NSRange) {
        let string = text.string as NSString
        let lines = string.paragraphRange(for: range)
        var start = lines.location
        text.beginEditing()
        while start < lines.upperBound {
            let lineRange = string.paragraphRange(for: NSRange(location: start, length: 0))
            let line = NoteLine(reading: string.substring(with: lineRange))
            let prefix = NSRange(location: lineRange.location, length: line.prefixLength)
            var pieces: [(NSRange, bold: Bool, italic: Bool)] = []
            text.enumerateAttributes(in: NSRange(location: prefix.upperBound, length: lineRange.length - prefix.length)) { attributes, range, _ in
                pieces.append((range, attributes[.noteBold] != nil, attributes[.noteItalic] != nil))
            }
            for (range, bold, italic) in pieces { text.setAttributes(attributes(of: line, bold: bold, italic: italic), range: range) }
            var hidden = attributes(of: NoteLine(kind: line.kind.isTask ? .task(done: false) : line.kind, level: line.level))
            hidden[.foregroundColor] = NSColor.clear
            text.setAttributes(hidden, range: prefix)
            start = lineRange.upperBound
        }
        text.endEditing()
    }

    static func notes(in text: NSAttributedString) -> RichNotes {
        func ranges(_ key: NSAttributedString.Key) -> [Range<Int>] {
            var found: [Range<Int>] = []
            text.enumerateAttribute(key, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                if value != nil { found.append(range.location..<range.upperBound) }
            }
            return found
        }
        return RichNotes(text: text.string, bold: ranges(.noteBold), italic: ranges(.noteItalic))
    }
}
