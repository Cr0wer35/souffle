import SwiftUI

/// L'interrupteur de Souffle : citron quand il est allumé. Il ne dessine pas son libellé, toujours écrit à gauche de la
/// ligne ; VoiceOver et le clavier le lisent, comme sur celui de macOS.
struct SwitchStyle: ToggleStyle {
    private static let size = CGSize(width: 42, height: 24)
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Theme.lime600 : Theme.border)
                .frame(width: Self.size.width, height: Self.size.height)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(Color.white)
                        .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                        .padding(2.5)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.2), value: configuration.isOn)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == SwitchStyle {
    static var souffle: SwitchStyle { SwitchStyle() }
}
