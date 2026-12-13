import SwiftUI

/// Bouton d'une action secondaire : blanc, au bord fin ; teinté quand il montre un état choisi.
struct SecondaryButtonStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1).fixedSize()
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(selected ? Theme.lime100 : Color.white))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.lime400 : Theme.border))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
