import SwiftUI

/// Bouton d'une action secondaire : blanc, au bord fin. `row` : à droite d'une ligne de réglage ; `destructive` : en
/// rouge, pour ce qui efface.
struct SecondaryButtonStyle: ButtonStyle {
    enum Size { case standard, row }

    var size: Size = .standard
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isRow = size == .row
        let shape = RoundedRectangle(cornerRadius: isRow ? 9 : 12)
        configuration.label
            .lineLimit(1).fixedSize()
            .font(AppFont.font(isRow ? 13 : 14, .semibold))
            .foregroundStyle(destructive ? StatusColors.red : Theme.ink)
            .padding(.horizontal, isRow ? 12 : 16)
            .frame(height: isRow ? 32 : 44)
            .background(shape.fill(configuration.isPressed ? Theme.surface : Color.white))
            .overlay(shape.strokeBorder(Theme.border))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
