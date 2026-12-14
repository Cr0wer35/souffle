import SwiftUI

/// Une carte du bord de l'écran (début d'appel, compte rendu prêt) : sombre comme la languette, arrondie du côté de
/// l'appel seulement, à la largeur des cartes.
struct EdgeCard: ViewModifier {
    static let width: CGFloat = 196
    /// La place de l'ombre autour de ce qui est dessiné, sauf du côté du bord.
    static let shadowMargin: CGFloat = 24

    let edge: ScreenEdge

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Color(white: 0.96))
            .padding(.vertical, 16)
            .padding(.horizontal, 14)
            .frame(width: Self.width)
            .background(edge.shape(radius: 18).fill(Theme.ink).edgeShadow(edge))
    }
}

extension View {
    func edgeCard(_ edge: ScreenEdge) -> some View {
        modifier(EdgeCard(edge: edge))
    }

    func edgeShadow(_ edge: ScreenEdge) -> some View {
        // Regroupé : sinon la bordure porte sa propre ombre à l'intérieur de la languette claire.
        compositingGroup().shadow(color: .black.opacity(0.22), radius: 10, x: edge == .right ? -2 : 2, y: 4)
    }
}
