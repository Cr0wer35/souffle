import AppKit

/// Un panneau sans bordure qui reçoit le clavier sans faire passer Souffle au premier plan : la recherche (⌘K) et la
/// petite fenêtre d'un appel. Fermé, le clavier revient à l'app d'où l'on vient.
final class KeyPanel: NSPanel {
    /// Échap, quand aucun champ ne l'a prise.
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
