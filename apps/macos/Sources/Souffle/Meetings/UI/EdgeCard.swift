import SwiftUI

/// Une carte du bord droit (début d'appel, compte rendu prêt) : sombre comme la languette, arrondie côté écran
/// seulement, à la largeur des cartes.
struct EdgeCard: ViewModifier {
    static let width: CGFloat = 196

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Color(white: 0.96))
            .padding(.vertical, 16)
            .padding(.horizontal, 14)
            .frame(width: Self.width)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18)
                    .fill(Theme.ink)
                    .shadow(color: .black.opacity(0.22), radius: 10, x: -2, y: 4)
            )
    }
}

extension View {
    func edgeCard() -> some View {
        modifier(EdgeCard())
    }
}
