import AppKit
import SwiftUI

/// Du texte libre, sur plusieurs lignes, sans cadre ni mise en forme (voir `RichNotesEditor`). Le texte tapé n'est ni corrigé ni
/// changé par macOS (un tiret reste un tiret).
struct NotesEditor: View {
    @Binding var text: String
    let placeholder: String
    var size: CGFloat = 15
    /// Le curseur y est dès l'ouverture.
    var takesFocus = false
    /// Échap ; nil : la touche ne fait rien.
    var onEscape: (() -> Void)?
    @Environment(\.rendersStillAnimations) private var rendersStill

    private static let lineSpacing: CGFloat = 6

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder).font(AppFont.font(size)).lineSpacing(Self.lineSpacing).foregroundStyle(Theme.secondaryText)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            if rendersStill {
                Text(text).font(AppFont.font(size)).lineSpacing(Self.lineSpacing).foregroundStyle(Theme.ink)
            } else {
                Field(text: $text, label: placeholder, size: size, lineSpacing: Self.lineSpacing, takesFocus: takesFocus, onEscape: onEscape)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private struct Field: NSViewRepresentable {
        @Binding var text: String
        let label: String
        let size: CGFloat
        let lineSpacing: CGFloat
        let takesFocus: Bool
        let onEscape: (() -> Void)?

        func makeNSView(context: Context) -> NSScrollView {
            let view = NotesTextView(frame: .zero)
            view.takesFocus = takesFocus
            view.delegate = context.coordinator
            view.prepareForNotes()
            view.isRichText = false
            view.textColor = NSColor(Theme.ink)
            view.font = AppFont.nsFont(size)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = lineSpacing
            view.defaultParagraphStyle = paragraph
            view.typingAttributes = [.font: AppFont.nsFont(size), .foregroundColor: NSColor(Theme.ink), .paragraphStyle: paragraph]
            view.setAccessibilityLabel(label)
            view.string = text
            return .holding(view)
        }

        func updateNSView(_ scroll: NSScrollView, context: Context) {
            context.coordinator.field = self
            // Un accent en cours de frappe (« ^ » avant « e ») est dans la vue mais pas encore dans `text` : le remplacer
            // l'effacerait, et la vue est mise à jour chaque seconde par l'horloge de l'enregistrement.
            guard let view = scroll.documentView as? NSTextView, !view.hasMarkedText(), view.string != text else { return }
            view.string = text // changé ailleurs (une autre réunion)
        }

        func makeCoordinator() -> Coordinator { Coordinator(field: self) }

        @MainActor
        final class Coordinator: NSObject, NSTextViewDelegate {
            var field: Field

            init(field: Field) { self.field = field }

            func textDidChange(_ notification: Notification) {
                guard let view = notification.object as? NSTextView else { return }
                field.text = view.string
            }

            /// Sans cela, Échap ouvre la liste des mots proposés par macOS.
            func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
                guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
                field.onEscape?()
                return true
            }
        }
    }
}

extension NSTextView {
    /// Sans cadre, toute la largeur, et le texte tapé tel quel : macOS ne corrige et ne remplace rien.
    func prepareForNotes() {
        allowsUndo = true
        drawsBackground = false
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        isVerticallyResizable = true
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        insertionPointColor = NSColor(Theme.lime600)
    }
}

extension NSScrollView {
    static func holding(_ view: NSTextView) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = view
        return scroll
    }
}

private final class NotesTextView: NSTextView {
    var takesFocus = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if takesFocus { window?.makeFirstResponder(self) }
    }
}
