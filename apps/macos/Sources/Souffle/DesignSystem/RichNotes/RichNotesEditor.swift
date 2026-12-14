import AppKit
import SouffleCore
import SwiftUI

/// Les notes de l'utilisateur : gras, italique, puces, numéros et cases à cocher, d'un bouton, d'un raccourci (⌘B, ⌘I) ou
/// en tapant « - », « 1. » ou « [] ». `text` est du Markdown.
struct RichNotesEditor: View {
    @Binding var text: String
    let formatting: NotesFormatting
    let placeholder: String
    /// Le curseur y est dès l'ouverture.
    var takesFocus = false
    /// Échap ; nil : la touche ne fait rien.
    var onEscape: (() -> Void)?

    private static let size: CGFloat = 15

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NotesToolbar(formatting: formatting)
            ZStack(alignment: .topLeading) {
                if text.isEmpty, !formatting.isComposing {
                    Text(placeholder).font(AppFont.font(Self.size)).lineSpacing(5).foregroundStyle(Theme.secondaryText)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                Field(text: $text, formatting: formatting, label: placeholder, size: Self.size, takesFocus: takesFocus, onEscape: onEscape)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private struct Field: NSViewRepresentable {
        @Binding var text: String
        let formatting: NotesFormatting
        let label: String
        let size: CGFloat
        let takesFocus: Bool
        let onEscape: (() -> Void)?

        func makeNSView(context: Context) -> NSScrollView {
            let view = RichNotesTextView(frame: .zero)
            // Les signes de liste se placent avec l'ancien moteur de texte de macOS : le demander suffit à y passer.
            _ = view.layoutManager
            view.style = RichNotesStyle(size: size)
            view.takesFocus = takesFocus
            view.formatting = formatting
            view.delegate = context.coordinator
            view.prepareForNotes()
            view.isRichText = true
            view.usesFontPanel = false
            view.setAccessibilityLabel(label)
            view.load(text)
            context.coordinator.shown = text
            formatting.editor = view
            return .holding(view)
        }

        func updateNSView(_ scroll: NSScrollView, context: Context) {
            context.coordinator.field = self
            guard let view = scroll.documentView as? RichNotesTextView else { return }
            formatting.editor = view
            // Un accent en cours de frappe est dans la vue mais pas encore dans `text` : le remplacer l'effacerait.
            guard !view.hasMarkedText(), context.coordinator.shown != text else { return }
            context.coordinator.shown = text
            view.load(text) // changé ailleurs (une autre réunion)
        }

        func makeCoordinator() -> Coordinator { Coordinator(field: self) }

        @MainActor
        final class Coordinator: NSObject, NSTextViewDelegate {
            var field: Field
            /// Le Markdown que la vue montre.
            var shown = ""
            private let undo = UndoManager()

            init(field: Field) { self.field = field }

            func undoManager(for view: NSTextView) -> UndoManager? { undo }

            func textDidChange(_ notification: Notification) {
                guard let view = notification.object as? RichNotesTextView else { return }
                // « ^ » attend sa lettre : il n'est pas encore écrit, et ne se garde pas.
                field.formatting.isComposing = view.hasMarkedText()
                guard !view.hasMarkedText() else { return }
                shown = view.notes.markdown
                field.text = shown
            }

            func textViewDidChangeSelection(_ notification: Notification) {
                (notification.object as? RichNotesTextView)?.selectionMoved()
            }

            func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange,
                          toCharacterRange new: NSRange) -> NSRange {
                textView.hasMarkedText() ? new : NoteEditing(textView.string).selection(new, from: old)
            }

            func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
                // Sans cela, Échap ouvre la liste des mots proposés par macOS.
                if selector == #selector(NSResponder.cancelOperation(_:)) {
                    field.onEscape?()
                    return true
                }
                return (textView as? RichNotesTextView)?.perform(selector) ?? false
            }
        }
    }
}

/// Les cinq gestes de mise en forme. Un clic ne prend pas le curseur au texte.
private struct NotesToolbar: View {
    let formatting: NotesFormatting

    var body: some View {
        HStack(spacing: 2) {
            button("Gras (⌘B)", .bold, isOn: formatting.isBold) { formatting.toggle(.bold) }
            button("Italique (⌘I)", .italic, isOn: formatting.isItalic) { formatting.toggle(.italic) }
            Capsule().fill(Theme.border).frame(width: 1, height: 16).padding(.horizontal, 5)
            button("Puces", .bullets, isOn: formatting.kind == .bullet) { formatting.toggle(.bullet) }
            button("Numéros", .numbers, isOn: formatting.kind == .number) { formatting.toggle(.number) }
            button("Cases à cocher (⌘↩ coche)", .checklist, isOn: formatting.kind.isTask) { formatting.toggle(.task(done: false)) }
        }
        .padding(.leading, -6)
    }

    private func button(_ name: String, _ icon: LineIcon, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            LineIconView(icon: icon, size: 16, weight: 2.3).foregroundStyle(isOn ? Theme.lime800 : Theme.secondaryText)
                .frame(width: 30, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(isOn ? Theme.lime100 : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
