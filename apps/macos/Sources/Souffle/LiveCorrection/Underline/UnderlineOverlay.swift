import AppKit
import SwiftUI

/// Fenêtre transparente de Souffle, au-dessus du champ : elle ne prend jamais la souris ni le clavier, et n'écrit
/// rien dans l'autre app. Rectangles d'écran AppKit ; nil : une plage que l'accessibilité n'a pas su placer, rien
/// n'est dessiné pour elle.
@MainActor
final class UnderlineOverlay {
    /// Place autour des rectangles pour le pointillé, sous la dernière ligne.
    private static let margin: CGFloat = 6
    private static let flashDuration: TimeInterval = 1

    private let panel: NSPanel
    private let hosting: NSHostingView<UnderlineView>
    /// Pour qu'un flash qui s'éteint ne cache pas des soulignements montrés depuis.
    private var showCount = 0

    init() {
        panel = NonKeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                            defer: true)
        panel.useBrandAppearance()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hosting = NSHostingView(rootView: UnderlineView(rects: [], style: .underline, size: .zero))
        panel.contentView = hosting
    }

    /// Les soulignements pointillés ; rien si aucune plage n'est placée.
    func show(_ rects: [CGRect?]) {
        present(rects.compactMap { $0 }, style: .underline)
    }

    /// Les mots corrigés brillent une seconde, puis s'effacent (d'un coup avec « Réduire les animations »).
    func flash(_ rects: [CGRect?]) {
        guard present(rects.compactMap { $0 }, style: .flash) else { return }
        let count = showCount
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(Self.flashDuration))
                guard let self, showCount == count else { return }
                hide()
            }
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.flashDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.showCount == count else { return }
                self.hide()
            }
        }
    }

    func hide() {
        showCount += 1
        panel.orderOut(nil)
    }

    /// Faux si rien n'est à dessiner.
    @discardableResult
    private func present(_ rects: [CGRect], style: UnderlineView.Style) -> Bool {
        showCount += 1
        guard let union = rects.dropFirst().reduce(rects.first, { $0?.union($1) }) else {
            panel.orderOut(nil)
            return false
        }
        let frame = union.insetBy(dx: -Self.margin, dy: -Self.margin)
        // Repère de la vue : origine en haut à gauche de la fenêtre.
        let local = rects.map { CGRect(x: $0.minX - frame.minX, y: frame.maxY - $0.maxY, width: $0.width, height: $0.height) }
        hosting.rootView = UnderlineView(rects: local, style: style, size: frame.size)
        panel.setFrame(frame, display: true)
        // Un flash peut encore s'éteindre (mode automatique : le reste est souligné juste après) : une animation nulle
        // remplace la sienne, sinon il emporterait les soulignements.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.orderFrontRegardless()
        return true
    }
}
