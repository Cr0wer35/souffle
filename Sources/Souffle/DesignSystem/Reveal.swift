import SwiftUI

/// Apparition d'un élément quand son écran s'affiche : il glisse un peu vers le haut et se révèle,
/// décalé de `order` crans pour que les éléments arrivent l'un après l'autre.
/// Avec « Réduire les animations » (Accessibilité de macOS), il apparaît sans mouvement.
private struct Reveal: ViewModifier {
    let shown: Bool
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .animation(Motion.reveal.delay(Double(order) * Motion.stagger), value: shown)
    }
}

/// Durées et ressorts communs à toute l'app.
enum Motion {
    static let reveal = Animation.spring(duration: 0.55, bounce: 0.22)
    static let stagger = 0.06
    /// Un chiffre qui défile jusqu'à sa valeur.
    static let count = Animation.spring(duration: 0.9, bounce: 0.1)
}

extension View {
    func reveal(_ shown: Bool, order: Int = 0) -> some View {
        modifier(Reveal(shown: shown, order: order))
    }
}
