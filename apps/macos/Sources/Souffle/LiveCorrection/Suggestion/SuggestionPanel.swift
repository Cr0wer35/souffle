import AppKit
import SouffleCore
import SwiftUI

/// Panneau de la suggestion, près du curseur. Ne devient jamais fenêtre clé ni principale, n'active pas Souffle et
/// laisse passer la souris : l'app où l'on tape garde le clavier et le focus. Seule la carte d'un mot souligné prend
/// la souris, pour son clic droit « Ne plus corriger ce mot ».
@MainActor
final class SuggestionPanel {
    private static let fadeIn: TimeInterval = 0.12

    /// Clic droit sur la carte d'un mot souligné, « Ne plus corriger ce mot ».
    var onNeverCorrect: () -> Void = {}
    /// Le geste affiché pour accepter.
    var acceptHint: SuggestionView.AcceptHint = .gesture(.rightOption)
    private let panel: NSPanel
    /// Un contrôleur plutôt qu'une simple vue : lui seul sait mesurer la vue pour une largeur donnée.
    private let hosting: NSHostingController<SuggestionView>
    /// Pour qu'un avis ne cache pas celui qui l'a remplacé.
    private var noticeCount = 0

    init() {
        panel = NonKeyPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.useBrandAppearance()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // L'ombre est dessinée par la carte elle-même.
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hosting = NSHostingController(rootView: SuggestionView(content: .notice("")))
        hosting.sizingOptions = []
        panel.contentView = hosting.view
    }

    /// Taille d'une carte (suggestion, mot souligné, avis), sans la marge de son ombre : à donner à `GhostPlacement`
    /// avant de la montrer.
    func size(for content: SuggestionView.Content) -> CGSize {
        let size = measure(content)
        let margin = 2 * SuggestionView.shadowMargin
        return CGSize(width: size.width - margin, height: size.height - margin)
    }

    /// Où poser cette carte, près de `anchor` (coordonnées d'accessibilité), sinon du champ.
    func origin(for content: SuggestionView.Content, near anchor: CGRect?, element: CGRect?) -> CGPoint {
        GhostPlacement.origin(panelSize: size(for: content), caret: anchor, element: element, screens: .current)
    }

    /// `origin` : coin bas gauche de la carte ; la fenêtre déborde de la marge de l'ombre.
    func show(_ suggestion: LiveCorrectionMachine.Suggestion, at origin: CGPoint) {
        present(content(for: suggestion), at: origin)
    }

    /// La carte courte d'un mot souligné, au survol.
    func show(_ span: CorrectionSpan, at origin: CGPoint) {
        present(content(for: span), at: origin)
    }

    /// La carte affichée, sans la marge de son ombre, en coordonnées d'écran ; nil si rien n'est affiché.
    var cardFrame: CGRect? {
        guard panel.isVisible else { return nil }
        return panel.frame.insetBy(dx: SuggestionView.shadowMargin, dy: SuggestionView.shadowMargin)
    }

    /// Un court avis à `origin` (coin bas gauche de la carte), le temps de `duration`, sauf si autre chose le remplace.
    func flash(_ message: String, at origin: CGPoint, for duration: Duration) {
        present(.notice(message), at: origin)
        let notice = noticeCount
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard let self, noticeCount == notice, case .notice = hosting.rootView.content else { return }
            hide()
        }
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func measure(_ content: SuggestionView.Content) -> CGSize {
        hosting.rootView = SuggestionView(content: content, neverCorrect: { [weak self] in self?.onNeverCorrect() })
        return hosting.sizeThatFits(in: CGSize(width: SuggestionView.maxWidth, height: .greatestFiniteMagnitude))
    }

    func present(_ content: SuggestionView.Content, at origin: CGPoint) {
        noticeCount += 1
        let margin = SuggestionView.shadowMargin
        if case .change = content { panel.ignoresMouseEvents = false } else { panel.ignoresMouseEvents = true }
        panel.setFrame(NSRect(origin: CGPoint(x: origin.x - margin, y: origin.y - margin), size: measure(content)),
                       display: true)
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

    /// Ce que montre la carte d'une suggestion, avec le geste affiché.
    func content(for suggestion: LiveCorrectionMachine.Suggestion) -> SuggestionView.Content {
        .suggestion(original: suggestion.block.text, changes: suggestion.diff.changes, hint: acceptHint)
    }

    /// Ce que montre la carte courte d'un mot souligné, avec le geste affiché.
    func content(for span: CorrectionSpan) -> SuggestionView.Content {
        .change(from: span.from, to: span.to, category: span.category, hint: acceptHint)
    }
}

extension [GhostPlacement.ScreenFrame] {
    @MainActor static var current: Self {
        NSScreen.screens.map { GhostPlacement.ScreenFrame(frame: $0.frame, visibleFrame: $0.visibleFrame) }
    }
}
