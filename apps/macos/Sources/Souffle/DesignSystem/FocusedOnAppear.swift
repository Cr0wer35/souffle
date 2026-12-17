import SwiftUI

/// Un champ qui apparaît pour qu'on y tape : il reçoit le clavier, texte sélectionné, et rend la main quand on clique
/// ailleurs.
private struct FocusedOnAppear: ViewModifier {
    let onLeave: () -> Void
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            // Au tour suivant : posé dès `onAppear`, le clavier va à un champ qui n'est pas encore dans la fenêtre, et se perd.
            .task {
                try? await Task.sleep(for: .milliseconds(30))
                focused = true
            }
            .onChange(of: focused) { _, isFocused in if !isFocused { onLeave() } }
    }
}

/// Le champ où arrive une dictée d'essai : il a le clavier dès qu'il apparaît, et le reprend quand sa fenêtre revient
/// devant (après les réglages de macOS, par exemple). Sans cela, le texte ne s'écrit nulle part.
private struct FocusedWithItsWindow: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .task { await take() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in Task { await take() } }
    }

    private func take() async {
        try? await Task.sleep(for: .milliseconds(30))
        focused = true
    }
}

extension View {
    func focusedWithItsWindow() -> some View {
        modifier(FocusedWithItsWindow())
    }

    func focusedOnAppear(onLeave: @escaping () -> Void) -> some View {
        modifier(FocusedOnAppear(onLeave: onLeave))
    }
}
