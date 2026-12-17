import AppKit
import SwiftUI

/// Le champ d'un essai : il a le clavier dès qu'il apparaît, et le reprend quand sa fenêtre revient devant (après les
/// réglages de macOS, par exemple). Sans cela, ce qu'on dit ne s'écrit nulle part.
struct TrialField: View {
    @Binding var text: String
    /// Un exemple, tant que le champ est vide.
    var example = ""
    /// Sélectionne tout en prenant le clavier, pour que la voix change ce texte.
    var selectsAll = false
    @FocusState private var focused: Bool

    var body: some View {
        TextEditor(text: $text)
            .font(AppFont.font(15))
            .lineSpacing(4)
            .scrollContentBackground(.hidden)
            .focused($focused)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(example).font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(14)
            .frame(maxWidth: 640, minHeight: 110, maxHeight: 110)
            .surfaceCard(highlighted: true)
            .task { await takeKeyboard() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in Task { await takeKeyboard() } }
            .onChange(of: selectsAll) { _, selects in if selects { Task { await takeKeyboard() } } }
    }

    private func takeKeyboard() async {
        // Au tour suivant : posé tout de suite, le clavier va à un champ qui n'est pas encore dans la fenêtre.
        try? await Task.sleep(for: .milliseconds(20))
        focused = true
        guard selectsAll else { return }
        try? await Task.sleep(for: .milliseconds(15))
        guard let field = NSApp.windows.first(where: \.isKeyWindow)?.firstResponder as? NSTextView, field.string == text else { return }
        field.selectAll(nil)
    }
}
