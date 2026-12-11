import SwiftUI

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
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(highlighted ? Theme.lime200 : .white))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(highlighted ? .clear : Theme.border))
    }
}
