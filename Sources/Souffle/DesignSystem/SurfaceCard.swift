import SwiftUI

extension View {
    /// Carte des maquettes : fond blanc, bord fin, coins arrondis. `highlighted` passe le bord en citron
    /// (étape validée, clé reconnue).
    func surfaceCard(cornerRadius: CGFloat = 16, highlighted: Bool = false) -> some View {
        background(RoundedRectangle(cornerRadius: cornerRadius).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(highlighted ? Theme.lime400 : Theme.border, lineWidth: highlighted ? 1.5 : 1)
            )
    }
}
