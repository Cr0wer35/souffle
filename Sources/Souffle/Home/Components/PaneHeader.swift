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

/// Grand chiffre dans une carte, avec son libellé.
struct StatCard: View {
    let label: String
    let value: String
    let caption: String
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(AppFont.font(13, .medium))
                .foregroundStyle(highlighted ? Theme.lime950.opacity(0.75) : Theme.secondaryText)
            Spacer(minLength: 12)
            Text(value).headline(34).foregroundStyle(highlighted ? Theme.lime950 : Theme.ink)
                .contentTransition(.numericText())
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
