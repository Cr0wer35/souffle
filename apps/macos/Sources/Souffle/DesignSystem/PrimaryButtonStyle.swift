import AppKit
import SwiftUI

/// Bouton principal : noir, ou citron pour l'action finale ; s'enfonce légèrement à l'appui.
struct PrimaryButtonStyle: ButtonStyle {
    var accent = false
    var height: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(accent ? Theme.lime950 : Color.white)
            .padding(.horizontal, 20)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 12).fill(accent ? Theme.lime400 : Theme.ink))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
