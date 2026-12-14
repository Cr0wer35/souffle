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

extension View {
    func focusedOnAppear(onLeave: @escaping () -> Void) -> some View {
        modifier(FocusedOnAppear(onLeave: onLeave))
    }
}
