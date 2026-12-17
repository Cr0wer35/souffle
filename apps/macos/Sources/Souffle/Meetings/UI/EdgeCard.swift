import SwiftUI

/// Une carte du bord de l'écran (début d'appel, compte rendu prêt) : blanche comme la languette, arrondie du côté de
/// l'appel seulement, à la largeur des cartes.
struct EdgeCard: ViewModifier {
    static let width: CGFloat = 196
    /// La place de l'ombre autour de ce qui est dessiné, sauf du côté du bord.
    static let shadowMargin: CGFloat = 24

    let edge: ScreenEdge

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Theme.ink)
            .padding(.vertical, 16)
            .padding(.horizontal, 14)
            .frame(width: Self.width)
            .background(EdgeSurface(edge: edge, radius: 18))
    }
}

/// Le fond de tout ce qui tient au bord de l'écran : blanc, un trait fin pour se détacher d'une page blanche, une ombre.
struct EdgeSurface: View {
    let edge: ScreenEdge
    let radius: CGFloat
    /// Le trait d'un état (en pause) ; nil : le trait fin des cartes.
    var border: Color?

    var body: some View {
        let shape = edge.shape(radius: radius)
        shape.fill(Color.white)
            .overlay(shape.strokeBorder(border ?? Theme.border, lineWidth: border == nil ? 1 : 2))
            // Regroupé : sinon le trait porte sa propre ombre à l'intérieur.
            .compositingGroup().shadow(color: .black.opacity(0.18), radius: 10, x: edge == .right ? -2 : 2, y: 4)
    }
}

extension View {
    func edgeCard(_ edge: ScreenEdge) -> some View {
        modifier(EdgeCard(edge: edge))
    }
}
