import SwiftUI

/// Des lignes dans une même carte (réglages, dictées, réunions) ; `RowDivider` les sépare.
struct RowGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            // Le fond d'une ligne survolée suit les coins.
            .clipShape(RoundedRectangle(cornerRadius: CardCorner.standard))
            .surfaceCard()
    }
}

/// Filet entre deux lignes, aligné sur leur texte.
struct RowDivider: View {
    /// Aussi la marge de chaque côté d'une ligne.
    static let inset: CGFloat = 18

    var body: some View {
        Rectangle().fill(Theme.border).frame(height: 1).padding(.leading, Self.inset)
    }
}

extension View {
    /// Fond d'une ligne cliquable : plus clair que celui d'une `Tag` grise, qui reste visible dessus.
    func rowBackground(hovered: Bool) -> some View {
        background(hovered ? Theme.surface.opacity(0.5) : Color.white)
    }
}
