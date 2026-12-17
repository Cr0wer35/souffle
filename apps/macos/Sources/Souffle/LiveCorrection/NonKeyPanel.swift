import AppKit

/// Un panneau sans bord peut parfois devenir clé ; celui-ci jamais : la carte et les soulignements laissent le
/// clavier et le focus à l'app où l'on tape.
final class NonKeyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
