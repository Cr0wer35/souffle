import AppKit
import SouffleCore
import SwiftUI

/// La petite fenêtre d'un appel, par-dessus Meet ou Zoom : elle prend le clavier pour les notes sans faire passer
/// Souffle au premier plan. Elle ne s'ouvre que sur un clic, se déplace par son fond, et se ferme avec l'enregistrement.
@MainActor
final class CallWindow {
    let model = CallWindowModel()
    private let tab: RecordingTabModel
    private let answer: MeetingConversation.Answer
    private lazy var panel = makePanel()
    /// Où l'utilisateur l'a laissée, le temps que Souffle tourne.
    private var leftAt: NSPoint?

    private static let gap: CGFloat = 16

    init(tab: RecordingTabModel, answer: @escaping MeetingConversation.Answer) {
        self.tab = tab
        self.answer = answer
        model.onFold = { [weak self] in self?.hide() }
    }

    func show(_ call: LiveCall) {
        if panel.isVisible, model.call === call { return panel.makeKeyAndOrderFront(nil) }
        prepare(call)
        place()
        tab.isWindowOpen = true
        panel.makeKeyAndOrderFront(nil)
    }

    /// La fenêtre de cette réunion, pas encore montrée.
    @discardableResult
    func prepare(_ call: LiveCall) -> NSPanel {
        if model.call !== call {
            model.conversation?.close()
            model.conversation = MeetingConversation(shortcuts: MeetingQuestion.duringCall, meeting: {
                .init(turns: call.turns, names: [:], userNotes: call.notes, isLive: true)
            }, answer: answer)
        }
        model.call = call
        let hosting = FirstClickHostingView(rootView: CallWindowView(model: model, tab: tab, call: call))
        hosting.sizingOptions = []
        panel.contentView = hosting
        return panel
    }

    /// Repliée dans la languette, ou l'enregistrement est fini.
    func hide() {
        guard panel.isVisible else { return }
        leftAt = panel.frame.origin
        panel.orderOut(nil)
        panel.contentView = nil
        tab.isWindowOpen = false
    }

    /// L'enregistrement de cette réunion est fini, ou une autre a commencé.
    func close(unless capturedID: UUID?) {
        guard let call = model.call, call.id != capturedID else { return }
        hide()
        model.call = nil
        model.conversation?.close()
        model.conversation = nil
        model.tab = .notes
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: CallWindowView.size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.useBrandAppearance()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        // Demandé à macOS, sans garantie : l'interface ne le promet pas.
        panel.sharingType = .none
        panel.onCancel = { [weak self] in self?.hide() }
        return panel
    }

    /// À côté de la languette, à sa hauteur ; ensuite, là où l'utilisateur l'a laissée si elle y tient encore.
    private func place() {
        let size = CallWindowView.size
        if let leftAt {
            let frame = NSRect(origin: leftAt, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(frame) }) {
                return panel.setFrame(frame, display: false)
            }
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        panel.setFrame(EdgePlacement.stored.frame(size: size, inset: -Self.gap, gap: Self.gap, in: visible), display: false)
    }
}
