import SwiftUI

/// Une carte blanche au milieu de la fenêtre, le reste voilé de blanc. Échap la ferme.
struct OverlaySheet<Content: View>: View {
    let width: CGFloat
    let label: String
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Color.white.opacity(0.82)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 34).padding(.top, 30).padding(.bottom, 24)
                .frame(width: width)
                .background {
                    // L'ombre sur le fond seul : posée sur le tout, elle déborde autour du texte.
                    RoundedRectangle(cornerRadius: 28).fill(Color.white)
                        .shadow(color: Theme.lime950.opacity(0.16), radius: 30, y: 14)
                }
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(Theme.border))
        }
        .onExitCommand(perform: close)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
