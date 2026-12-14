import AppKit
import Observation
import SouffleCore

/// Ce que la barre des notes montre allumé, et le champ auquel ses boutons parlent.
@MainActor
@Observable
final class NotesFormatting {
    enum Style {
        case bold, italic

        var key: NSAttributedString.Key { self == .bold ? .noteBold : .noteItalic }
    }

    private(set) var isBold = false
    private(set) var isItalic = false
    private(set) var kind = NoteLine.Kind.plain
    /// Un accent attend sa lettre.
    var isComposing = false
    @ObservationIgnored weak var editor: RichNotesTextView?

    func toggle(_ style: Style) {
        focus()
        editor?.toggle(style)
    }

    func toggle(_ kind: NoteLine.Kind) {
        focus()
        editor?.toggle(kind)
    }

    private func focus() {
        guard let editor, let window = editor.window, window.firstResponder !== editor else { return }
        window.makeFirstResponder(editor)
    }

    /// Appelé à chaque frappe : la barre ne se redessine que si quelque chose change.
    func show(bold: Bool, italic: Bool, kind: NoteLine.Kind) {
        if isBold != bold { isBold = bold }
        if isItalic != italic { isItalic = italic }
        if self.kind != kind { self.kind = kind }
    }
}
