import AppKit
import SwiftUI

/// La fenêtre d'un menu ouvert, sous le bouton qui l'ouvre. Un clic à côté, Échap ou un choix la ferme ; ses touches ne
/// sont lues que dans cette fenêtre, et seulement tant qu'elle est là.
@MainActor
final class MenuPanelController: NSObject, NSWindowDelegate {
    enum Edge {
        case leading, trailing
    }

    private static let gap: CGFloat = 6

    private var panel: KeyPanel?
    private var model: MenuModel?
    private var keyMonitor: Any?
    /// Le clic qui ferme le menu en touchant son bouton ne doit pas le rouvrir.
    private var closedAt: TimeInterval = 0

    var isOpen: Bool { panel != nil }

    func toggle(under anchor: NSView, aligned edge: Edge, width: CGFloat, groups: [[MenuLine]]) {
        if isOpen { return close() }
        if ProcessInfo.processInfo.systemUptime - closedAt < 0.2 { return }
        open(under: anchor, aligned: edge, width: width, groups: groups)
    }

    func close() {
        let parent = panel?.parent
        dismiss()
        parent?.makeKey()
    }

    private func dismiss() {
        guard let panel else { return }
        self.panel = nil
        model = nil
        closedAt = ProcessInfo.processInfo.systemUptime
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// Un clic ailleurs : le clavier est déjà à la fenêtre cliquée.
    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }

    private func open(under anchor: NSView, aligned edge: Edge, width: CGFloat, groups: [[MenuLine]]) {
        guard let window = anchor.window else { return }
        let model = MenuModel(groups: groups) { [weak self] in self?.close() }
        let content = FirstClickHostingView(rootView: MenuPanelView(model: model, width: width))
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: true)
        panel.useBrandAppearance()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.contentView = content
        panel.delegate = self
        panel.setFrameOrigin(origin(of: content.fittingSize, under: anchor, in: window, aligned: edge))
        window.addChildWindow(panel, ordered: .above)
        (self.panel, self.model) = (panel, model)
        startKeys(in: panel)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Sous le bouton ; au-dessus quand l'écran s'arrête avant, et jamais hors de ses bords.
    private func origin(of size: NSSize, under anchor: NSView, in window: NSWindow, aligned edge: Edge) -> NSPoint {
        let button = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        var origin = NSPoint(x: edge == .leading ? button.minX : button.maxX - size.width, y: button.minY - Self.gap - size.height)
        guard let area = (window.screen ?? NSScreen.main)?.visibleFrame else { return origin }
        if origin.y < area.minY { origin.y = min(button.maxY + Self.gap, area.maxY - size.height) }
        origin.x = min(max(origin.x, area.minX), area.maxX - size.width)
        return origin
    }

    private func startKeys(in panel: NSPanel) {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self, event.window === panel else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case 125: model?.moveLine(by: 1)
        case 126: model?.moveLine(by: -1)
        case 123: model?.moveColumn(by: -1)
        case 124: model?.moveColumn(by: 1)
        case 36, 76, 49: model?.runPointed()
        case 53, 48: close()
        default: return false
        }
        sayPointed(after: event)
        return true
    }

    /// Les flèches déplacent un choix dessiné, pas le curseur de VoiceOver : il faut le lui dire.
    private func sayPointed(after event: NSEvent) {
        guard (123...126).contains(event.keyCode), let panel, let choice = model?.pointedChoice else { return }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: choice.isSelected ? "\(choice.title), choisi" : choice.title,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}
