import AppKit
import SouffleCore
import SwiftUI

/// Panneau de la suggestion, près du curseur. Ne devient jamais fenêtre clé ni principale, n'active pas Souffle et
/// laisse passer la souris : l'app où l'on tape garde le clavier et le focus.
@MainActor
final class SuggestionPanel {
    private static let fadeIn: TimeInterval = 0.12

    /// Le geste affiché pour accepter.
    var acceptHint: SuggestionView.AcceptHint = .rightOption
    private let panel: NSPanel
    /// Un contrôleur plutôt qu'une simple vue : lui seul sait mesurer la vue pour une largeur donnée.
    private let hosting: NSHostingController<SuggestionView>

    init() {
        panel = NonKeyPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hosting = NSHostingController(rootView: SuggestionView(corrected: "", highlights: [], hint: .rightOption))
        hosting.sizingOptions = []
        panel.contentView = hosting.view
    }

    /// Taille que prendra le panneau pour cette suggestion : à donner à `GhostPlacement` avant `show`.
    func size(for suggestion: LiveCorrectionMachine.Suggestion) -> CGSize {
        hosting.rootView = view(for: suggestion)
        return hosting.sizeThatFits(in: CGSize(width: SuggestionView.maxWidth, height: .greatestFiniteMagnitude))
    }

    func show(_ suggestion: LiveCorrectionMachine.Suggestion, at origin: CGPoint) {
        let size = size(for: suggestion)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // « Réduire les animations » : le panneau apparaît d'un coup.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            return
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.fadeIn
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func view(for suggestion: LiveCorrectionMachine.Suggestion) -> SuggestionView {
        SuggestionView(corrected: suggestion.corrected, highlights: suggestion.diff.highlights, hint: acceptHint)
    }
}

/// Un panneau sans bord peut parfois devenir clé ; celui-ci jamais.
private final class NonKeyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
