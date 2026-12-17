import AppKit
import SwiftUI

/// Bouton principal, citron : un seul par écran. Les autres actions prennent `SecondaryButtonStyle`.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(Theme.lime950)
            .padding(.horizontal, 20)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.lime400))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
