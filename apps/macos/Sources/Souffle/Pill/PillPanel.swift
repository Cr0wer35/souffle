import AppKit
import SwiftUI

/// Panneau non activant en bas de l'écran actif : il ne prend jamais le focus de l'app cible.
@MainActor
final class PillPanel {
    private static let size = NSSize(width: 360, height: 64)
    private static let bottomMargin: CGFloat = 24

    let model = PillModel()
    private let panel: NSPanel

    init() {
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.useBrandAppearance()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let hosting = NSHostingView(rootView: PillView(model: model))
        // Taille fixe : pas de mise en page de la fenêtre à chaque image de l'onde.
        hosting.sizingOptions = []
        panel.contentView = hosting
    }

    func show(_ phase: PillModel.Phase) {
        model.phase = phase
        if phase == .hidden {
            panel.orderOut(nil)
            return
        }
        position()
        panel.orderFrontRegardless()
    }

    /// Affiche une phase finale puis masque la pastille, sauf si une autre dictée a démarré entre-temps.
    func flash(_ phase: PillModel.Phase, for duration: Duration) {
        show(phase)
        Task { @MainActor in
            try? await Task.sleep(for: duration)
            if model.phase == phase { show(.hidden) }
        }
    }

    private func position() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let origin = NSPoint(x: visible.midX - Self.size.width / 2, y: visible.minY + Self.bottomMargin)
        panel.setFrame(NSRect(origin: origin, size: Self.size), display: true)
    }
}
