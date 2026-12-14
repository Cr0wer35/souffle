import AppKit
import SwiftUI

/// Un bouton qui ouvre un menu de Souffle. `Menu` et `Picker` de SwiftUI ouvrent celui de macOS : ni dessins, ni icônes
/// à nous. Le clavier (↑ ↓ ← → ↩ Échap), la mise au point et VoiceOver marchent comme avec eux.
struct DropMenu<Label: View>: View {
    let name: String
    var value: String?
    var edge = MenuPanelController.Edge.trailing
    var width: CGFloat = 250
    /// Lu à l'ouverture.
    let groups: () -> [[MenuLine]]
    @ViewBuilder let label: Label
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        label
            .accessibilityHidden(true)
            .overlay(MenuAnchor(name: name, value: value, edge: edge, width: width, isEnabled: isEnabled, groups: groups))
            .opacity(isEnabled ? 1 : 0.4)
            .help(value == nil ? name : "")
    }
}

/// Un choix parmi quelques-uns : la valeur d'aujourd'hui, et le menu des autres.
struct SelectMenu<Value: Hashable>: View {
    let name: String
    let choices: [(value: Value, title: String)]
    let selection: Value
    var width: CGFloat = 250
    let select: (Value) -> Void

    private var title: String { choices.first { $0.value == selection }?.title ?? "" }

    var body: some View {
        DropMenu(name: name, value: title, width: width) {
            [choices.map { choice in
                .row(MenuChoice(title: choice.title, isSelected: choice.value == selection) { select(choice.value) })
            }]
        } label: {
            HStack(spacing: 8) {
                Text(title).font(AppFont.font(13, .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                LineIconView(icon: .down, size: 13, weight: 2.4).foregroundStyle(Theme.secondaryText)
            }
            .padding(.leading, 14).padding(.trailing, 11)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.surface))
            .fixedSize()
        }
    }
}

/// La partie du bouton que macOS connaît : le clic, la touche Espace et VoiceOver. Elle ne dessine que l'anneau du clavier.
private struct MenuAnchor: NSViewRepresentable {
    let name: String
    let value: String?
    let edge: MenuPanelController.Edge
    let width: CGFloat
    let isEnabled: Bool
    let groups: () -> [[MenuLine]]

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.setAccessibilityElement(true)
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.isEnabled = isEnabled
        view.setAccessibilityRole(value == nil ? .menuButton : .popUpButton)
        view.setAccessibilityLabel(name)
        view.setAccessibilityValue(value)
        view.setAccessibilityEnabled(isEnabled)
        view.toggle = { [weak view] in
            guard let view else { return }
            view.panel.toggle(under: view, aligned: edge, width: width, groups: groups())
        }
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: ()) {
        view.panel.close()
    }
}

private final class AnchorView: NSView {
    let panel = MenuPanelController()
    var isEnabled = true
    var toggle: () -> Void = {}

    override var acceptsFirstResponder: Bool { isEnabled && NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }

    override func mouseDown(with event: NSEvent) {
        if isEnabled { toggle() }
    }

    override func keyDown(with event: NSEvent) {
        guard isEnabled, [49, 36, 125].contains(Int(event.keyCode)) else { return super.keyDown(with: event) }
        toggle()
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        toggle()
        return true
    }
}
