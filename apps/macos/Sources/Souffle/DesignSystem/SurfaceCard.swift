import SwiftUI

/// Les coins des cartes : deux tailles pour toute l'app.
enum CardCorner {
    /// Listes, réglages, choix, champs.
    static let standard: CGFloat = 16
    /// Grands chiffres et graphiques (Accueil, Progression).
    static let figure: CGFloat = 20
}

extension View {
    /// Carte des maquettes : fond blanc, bord fin, coins arrondis. `highlighted` passe le bord en citron
    /// (étape validée, clé reconnue). Le bord est dessiné à l'intérieur : un défilement ne le coupe pas.
    func surfaceCard(cornerRadius: CGFloat = CardCorner.standard, highlighted: Bool = false) -> some View {
        background(RoundedRectangle(cornerRadius: cornerRadius).fill(Color.white))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(highlighted ? Theme.lime400 : Theme.border, lineWidth: highlighted ? 1.5 : 1)
            )
    }
}
