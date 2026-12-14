import SwiftUI

/// La forme commune de `SectionSwitcher` et `TextSwitcher` : un rail clair, le choix en blanc, comme l'onglet choisi
/// dans la barre latérale.
extension View {
    func switcherRail(onSurface: Bool = false) -> some View {
        padding(3).background(RoundedRectangle(cornerRadius: 12).fill(onSurface ? Color(hex: 0xE9EBE4) : Theme.surface))
    }

    /// Le texte garde sa graisse : choisir un onglet ne déplace pas les autres.
    func switcherChoice(selected: Bool, height: CGFloat) -> some View {
        foregroundStyle(selected ? Theme.ink : Theme.secondaryText)
            .padding(.horizontal, 13).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 9).fill(selected ? Color.white : Color.clear))
            .contentShape(Rectangle())
    }
}
