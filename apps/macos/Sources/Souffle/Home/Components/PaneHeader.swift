import SwiftUI

/// Le rythme commun des pages.
enum PaneLayout {
    /// De l'en-tête au contenu.
    static let headerSpacing: CGFloat = 22
    /// Entre deux parties titrées.
    static let sectionSpacing: CGFloat = 28
    /// Entre deux cartes côte à côte, ou l'une sous l'autre.
    static let cardSpacing: CGFloat = 16
    /// Réglages, Plume, Confidentialité : au-delà, un libellé et son contrôle s'éloignent trop. Les listes prennent tout.
    static let formWidth: CGFloat = 760
}

/// Titre d'un onglet et sa phrase d'explication.
struct PaneHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).headline(30)
            Text(subtitle)
                .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Grand chiffre dans une carte, avec son libellé. Le chiffre défile depuis zéro quand `shown` devient vrai.
struct StatCard: View {
    let label: String
    let number: Int?
    var format: (Int) -> String = { $0.formatted() }
    let caption: String
    var highlighted = false
    var shown = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(AppFont.font(13, .medium))
                .foregroundStyle(highlighted ? Theme.lime950.opacity(0.75) : Theme.secondaryText)
            Spacer(minLength: 12)
            Text(number.map { format(shown ? $0 : 0) } ?? "–").headline(34).foregroundStyle(highlighted ? Theme.lime950 : Theme.ink)
                .contentTransition(.numericText())
                .animation(Motion.count, value: shown)
            // Hauteur de deux lignes réservée : les chiffres restent alignés d'une carte à l'autre.
            Text(caption).font(AppFont.font(12))
                .foregroundStyle(highlighted ? Theme.lime950.opacity(0.75) : Theme.secondaryText)
                .lineLimit(2)
                .frame(height: 32, alignment: .topLeading)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: CardCorner.figure).fill(highlighted ? Theme.lime200 : .white))
        .overlay(RoundedRectangle(cornerRadius: CardCorner.figure).strokeBorder(highlighted ? .clear : Theme.border))
    }
}
