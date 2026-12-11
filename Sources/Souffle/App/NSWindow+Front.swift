import AppKit

extension NSWindow {
    /// Depuis macOS 14, une app de barre des menus lancée sans clic de l'utilisateur ne passe pas
    /// au premier plan avec un simple activate() : sa fenêtre reste derrière l'app active.
    /// orderFrontRegardless() la place devant quand même, puis on demande l'activation.
    @MainActor
    func bringToFront() {
        orderFrontRegardless()
        makeKey()
        NSApp.activate()
    }
}
