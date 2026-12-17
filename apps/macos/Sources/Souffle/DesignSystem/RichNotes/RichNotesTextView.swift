import AppKit
import SouffleCore

/// Le champ des notes : du texte, des listes et des cases à cocher. Les règles sont dans `NoteEditing` (testées) ; ici, les
/// touches, la souris et le dessin. Tout changement passe par `shouldChangeText` et `didChangeText` : ⌘Z le défait.
final class RichNotesTextView: NSTextView {
    var style = RichNotesStyle(size: 15)
    var takesFocus = false
    weak var formatting: NotesFormatting?
    /// Ce que la frappe en cours a touché, pour ne refaire l'apparence que de ces lignes.
    private var changed: (range: NSRange, length: Int)?

    private var editing: NoteEditing { NoteEditing(string) }

    var notes: RichNotes { textStorage.map(RichNotesStyle.notes(in:)) ?? RichNotes(text: string) }

    /// Remplace tout, sans annulation possible : d'autres notes.
    func load(_ markdown: String) {
        textStorage?.setAttributedString(style.attributed(RichNotes(markdown: markdown)))
        undoManager?.removeAllActions()
        needsDisplay = true
        selectionMoved()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if takesFocus { window?.makeFirstResponder(self) }
    }

    // MARK: - Changements

    override func shouldChangeText(inRanges affectedRanges: [NSValue], replacementStrings: [String]?) -> Bool {
        guard super.shouldChangeText(inRanges: affectedRanges, replacementStrings: replacementStrings) else { return false }
        let ranges = affectedRanges.map(\.rangeValue)
        changed = ranges.first.map { (ranges.dropFirst().reduce($0, NSUnionRange), string.utf16.count) }
        return true
    }

    override func didChangeText() {
        // Un accent en cours de frappe (« ^ » avant « e ») est souligné par macOS : on attend qu'il soit posé.
        if !hasMarkedText(), let textStorage {
            let all = NSRange(location: 0, length: textStorage.length)
            let touched = changed.map {
                NSRange(location: $0.range.location, length: max(0, $0.range.length + textStorage.length - $0.length))
            }
            style.apply(to: textStorage, in: touched.map { NSIntersectionRange($0, all) } ?? all)
            changed = nil
        }
        // Un nombre plus bas a pu changer.
        needsDisplay = true
        super.didChangeText()
    }

    @discardableResult
    private func apply(_ change: NoteChange?) -> Bool {
        guard let change, let textStorage else { return false }
        breakUndoCoalescing()
        guard shouldChangeText(inRanges: change.edits.map { NSValue(range: $0.range) },
                               replacementStrings: change.edits.map(\.replacement)) else { return true }
        textStorage.beginEditing()
        for edit in change.edits.reversed() { textStorage.replaceCharacters(in: edit.range, with: edit.replacement) }
        textStorage.endEditing()
        didChangeText()
        breakUndoCoalescing()
        setSelectedRange(change.selection)
        scrollRangeToVisible(change.selection)
        selectionMoved()
        return true
    }

    private func replace(_ range: NSRange, with piece: NSAttributedString) {
        guard let textStorage, shouldChangeText(in: range, replacementString: piece.string) else { return }
        textStorage.replaceCharacters(in: range, with: piece)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + piece.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: - Touches

    /// true : la touche est faite.
    func perform(_ selector: Selector) -> Bool {
        let selection = selectedRange()
        switch selector {
        case #selector(insertNewline(_:)), #selector(insertLineBreak(_:)), #selector(insertNewlineIgnoringFieldEditor(_:)):
            breakUndoCoalescing() // ⌘Z ne défait jamais plus d'une ligne tapée
            return apply(editing.newline(selection))
        case #selector(deleteBackward(_:)), #selector(deleteWordBackward(_:)), #selector(deleteToBeginningOfLine(_:)):
            return apply(editing.backspace(selection))
        case #selector(deleteForward(_:)), #selector(deleteWordForward(_:)), #selector(deleteToEndOfLine(_:)),
             #selector(deleteToEndOfParagraph(_:)):
            return apply(editing.deleteForward(selection))
        case #selector(insertTab(_:)):
            return apply(editing.indent(by: 1, selection)) || editing.line(at: selection.location).kind != .plain
        case #selector(insertBacktab(_:)):
            apply(editing.indent(by: -1, selection))
            return true
        default:
            return false
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if string as? String == " ", !hasMarkedText(), apply(editing.space(selectedRange())) { return }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        if window?.firstResponder === self, keys == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "b": toggle(.bold); return true
            case "i": toggle(.italic); return true
            case "\r": return apply(editing.tickLine(at: selectedRange()))
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: - Mise en forme

    func toggle(_ kind: NoteLine.Kind) {
        apply(editing.toggle(kind, selectedRange()))
    }

    func toggle(_ style: NotesFormatting.Style) {
        let selection = selectedRange()
        guard selection.length > 0, let textStorage else {
            // Rien de sélectionné : ce qui va être tapé.
            let line = editing.line(at: selection.location)
            let isOn = typingAttributes[style.key] != nil
            let (bold, italic) = (typingAttributes[.noteBold] != nil, typingAttributes[.noteItalic] != nil)
            typingAttributes = self.style.attributes(of: line, bold: style == .bold ? !isOn : bold, italic: style == .italic ? !isOn : italic)
            return showState()
        }
        let isOn = isEverywhere(style.key, in: selection)
        breakUndoCoalescing()
        guard shouldChangeText(in: selection, replacementString: nil) else { return }
        if isOn { textStorage.removeAttribute(style.key, range: selection) } else { textStorage.addAttribute(style.key, value: true, range: selection) }
        didChangeText()
        selectionMoved()
    }

    /// Les signes de liste et les espaces ne comptent pas.
    private func isEverywhere(_ key: NSAttributedString.Key, in range: NSRange) -> Bool {
        guard let textStorage else { return false }
        var isOn = true
        textStorage.enumerateAttributes(in: range) { attributes, piece, stop in
            let isHidden = attributes[.foregroundColor] as? NSColor == .clear
            let words = (string as NSString).substring(with: piece).trimmingCharacters(in: .whitespacesAndNewlines)
            if attributes[key] == nil, !isHidden, !words.isEmpty { (isOn, stop.pointee) = (false, true) }
        }
        return isOn
    }

    /// Au début d'une ligne de liste vide, macOS prendrait l'apparence du signe, qui est transparent.
    func selectionMoved() {
        let selection = selectedRange()
        let line = editing.line(at: selection.location)
        let string = string as NSString
        let lineStart = string.paragraphRange(for: NSRange(location: selection.location, length: 0)).location
        let hasTextBefore = selection.location > lineStart + line.prefixLength
        let reference = selection.length > 0 || !hasTextBefore ? selection.location : selection.location - 1
        let isText = reference < string.length && !(selection.length == 0 && !hasTextBefore && string.character(at: reference) == 10)
        let nearby = isText ? textStorage?.attributes(at: reference, effectiveRange: nil) ?? [:] : [:]
        if !hasMarkedText() {
            typingAttributes = style.attributes(of: line, bold: nearby[.noteBold] != nil, italic: nearby[.noteItalic] != nil)
        }
        showState()
    }

    private func showState() {
        let selection = selectedRange()
        let isOn = { (key: NSAttributedString.Key) in
            selection.length > 0 ? self.isEverywhere(key, in: selection) : self.typingAttributes[key] != nil
        }
        formatting?.show(bold: isOn(.noteBold), italic: isOn(.noteItalic), kind: editing.line(at: selection.location).kind)
    }

    // MARK: - Copier, coller

    /// Des notes à des notes, tout revient à l'identique ; les autres apps lisent `.string`.
    private static let ownType = NSPasteboard.PasteboardType("com.cr0wer35.souffle.notes")

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [Self.ownType, .string] }
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [Self.ownType, .string] }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let piece = textStorage?.attributedSubstring(from: selectedRange()) else { return false }
        let notes = RichNotesStyle.notes(in: piece)
        switch type {
        case Self.ownType: return pasteboard.setString(notes.markdown, forType: type)
        case .string: return pasteboard.setString(notes.sharedText, forType: type)
        default: return false
        }
    }

    /// Coller et déposer. Une dictée arrive aussi par là.
    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == Self.ownType || type == .string, let text = pasteboard.string(forType: type) else { return false }
        insert(text, from: type == Self.ownType ? .souffle : .elsewhere)
        return true
    }

    private func insert(_ markdown: String, from origin: RichNotes.Origin) {
        var range = selectedRange()
        let here = NoteEditing(string).line(at: range.location)
        let lineStart = (string as NSString).paragraphRange(for: NSRange(location: range.location, length: 0)).location
        var notes = RichNotes(markdown: markdown, from: origin)
        if here.kind != .plain, range.location == lineStart + here.prefixLength, NoteLine(reading: notes.text).kind != .plain {
            // Une liste collée dans une ligne de liste vide la remplace.
            range = NSRange(location: lineStart, length: range.upperBound - lineStart)
        } else if range.location > lineStart {
            notes = RichNotes(markdown: markdown, startsInLine: true, from: origin)
        }
        replace(range, with: style.attributed(notes))
    }

    // MARK: - VoiceOver

    override func accessibilityValue() -> String? { NoteLine.spoken(string) }

    override func accessibilityString(for range: NSRange) -> String? {
        let spoken = NoteLine.spoken(string) as NSString
        return range.upperBound <= spoken.length ? spoken.substring(with: range) : nil
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        accessibilityString(for: range).map(NSAttributedString.init(string:))
    }

    // MARK: - Signes de liste

    private struct Mark {
        let line: NoteLine
        let number: Int
        let location: Int
        /// Le milieu du signe, à mi-hauteur des majuscules.
        let center: NSPoint
        let baseline: CGFloat
    }

    private func marks(in area: NSRect) -> [Mark] {
        guard let layoutManager else { return [] }
        let source = string.components(separatedBy: "\n")
        let lines = source.map { NoteLine(reading: $0) }
        let font = AppFont.nsFont(style.size)
        var start = 0
        return source.indices.compactMap { index in
            defer { start += source[index].utf16.count + 1 }
            let line = lines[index]
            guard line.kind != .plain else { return nil }
            let glyph = layoutManager.glyphIndexForCharacter(at: start + line.level)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let top = fragment.minY + textContainerOrigin.y
            guard top <= area.maxY, top + fragment.height >= area.minY else { return nil }
            let baseline = top + layoutManager.location(forGlyphAt: glyph).y
            return Mark(line: line, number: line.kind == .number ? NoteLine.number(ofLine: index, in: lines) : 0, location: start,
                        center: NSPoint(x: textContainerOrigin.x + CGFloat(line.level) * RichNotesStyle.step + CheckBox.side / 2 + 1,
                                        y: baseline - font.capHeight / 2),
                        baseline: baseline)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        for mark in marks(in: dirtyRect) { draw(mark) }
    }

    private func draw(_ mark: Mark) {
        switch mark.line.kind {
        case .plain: break
        case .bullet:
            NSColor(Theme.lime500).setFill()
            NSBezierPath(ovalIn: NSRect(x: mark.center.x - 3, y: mark.center.y - 3, width: 6, height: 6)).fill()
        case .number:
            let font = AppFont.nsFont(style.size, bold: true)
            let label = NSAttributedString(string: "\(mark.number).", attributes: [.font: font, .foregroundColor: NSColor(Theme.lime700)])
            label.draw(at: NSPoint(x: mark.center.x - CheckBox.side / 2 - 1, y: mark.baseline - font.ascender))
        case .task(let done):
            drawBox(done, around: mark.center)
        }
    }

    /// Le même dessin que `CheckBox`.
    private func drawBox(_ isOn: Bool, around center: NSPoint) {
        let side = CheckBox.side
        let frame = NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        let box = NSBezierPath(roundedRect: frame, xRadius: CheckBox.corner, yRadius: CheckBox.corner)
        box.lineWidth = 1.5
        (isOn ? NSColor(Theme.lime400) : .white).setFill()
        box.fill()
        NSColor(isOn ? Theme.lime600 : Theme.muted).setStroke()
        box.stroke()
        guard isOn else { return }
        let scale: CGFloat = 12 / 24
        let check = LineIcon.check.path.applying(CGAffineTransform(translationX: center.x - 6, y: center.y - 6).scaledBy(x: scale, y: scale))
        let path = NSBezierPath(cgPath: check.cgPath)
        (path.lineWidth, path.lineCapStyle, path.lineJoinStyle) = (3.4 * scale, .round, .round)
        NSColor(Theme.lime950).setStroke()
        path.stroke()
    }

    // MARK: - Cocher

    private func box(at event: NSEvent) -> Mark? {
        let point = convert(event.locationInWindow, from: nil)
        return marks(in: NSRect(origin: point, size: .zero).insetBy(dx: 0, dy: -2)).first {
            $0.line.kind.isTask && abs(point.x - $0.center.x) <= 12 && abs(point.y - $0.center.y) <= 12
        }
    }

    /// La petite fenêtre n'a pas le clavier pendant l'appel : un premier clic coche déjà, ou pose le curseur.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let box = box(at: event) else { return super.mouseDown(with: event) }
        apply(editing.tick(at: box.location, keeping: selectedRange()))
    }

    override func mouseMoved(with event: NSEvent) {
        if box(at: event) == nil { super.mouseMoved(with: event) } else { NSCursor.pointingHand.set() }
    }
}
