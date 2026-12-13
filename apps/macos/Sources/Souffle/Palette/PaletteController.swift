import AppKit
import SwiftUI

/// La fenêtre de la recherche : un panneau qui ne fait pas passer Souffle au premier plan. L'app d'où l'on vient
/// reste devant ; Échap ou un clic à côté ferme, et l'on retrouve sa place. Seul ↩ sur un résultat ouvre Souffle.
@MainActor
final class PaletteController: NSObject, NSWindowDelegate {
    let model: PaletteModel
    private lazy var panel = makePanel()
    /// Les touches ↑ ↓ ↩ Échap, seulement dans ce panneau et seulement pendant qu'il est ouvert : jamais ailleurs.
    private var keyMonitor: Any?

    init(model: PaletteModel) {
        self.model = model
        super.init()
        model.onClose = { [weak self] in self?.hide() }
    }

    func toggle() {
        panel.isVisible ? hide() : show()
    }

    func show() {
        model.reset()
        place()
        panel.makeKeyAndOrderFront(nil)
        startKeys()
    }

    func hide() {
        stopKeys()
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    // MARK: - Panneau

    private func makePanel() -> NSPanel {
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: PaletteView.size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.useBrandAppearance()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PaletteView(model: model))
        return panel
    }

    /// Au centre de l'écran où se trouve la souris, au tiers de sa hauteur.
    private func place() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let size = PaletteView.size
        let origin = NSPoint(x: area.midX - size.width / 2, y: area.maxY - area.height * 0.22 - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    // MARK: - Touches

    private func startKeys() {
        stopKeys()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func stopKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case 125: model.move(by: 1)
        case 126: model.move(by: -1)
        case 53: hide()
        case 36, 76:
            if event.modifierFlags.contains(.command) {
                guard let text = model.copySelection() else { return true }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            } else {
                model.open()
            }
        default: return false
        }
        return true
    }
}

/// Un panneau sans bordure peut recevoir le clavier.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
