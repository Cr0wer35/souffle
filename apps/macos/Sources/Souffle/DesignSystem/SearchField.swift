import SwiftUI

/// Le champ de recherche commun aux onglets (Historique, Réunions) : même forme, même raccourci ⌘F partout.
/// ⌘F le met au premier plan ; Échap efface, puis rend la main ; « ⌘F » s'affiche tant qu'il est au repos.
/// ⌘K reste à la recherche partout (`PaletteController`).
struct SearchField: View {
    let placeholder: String
    @Binding var text: String
    /// Nombre de résultats, montré pendant une recherche (nil : rien).
    var resultCount: Int?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(focused ? Theme.lime600 : Theme.secondaryText)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(AppFont.font(14))
                .focused($focused)
                .onExitCommand(perform: escape)
            trailing
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 12).fill(focused ? Color.white : Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(focused ? Theme.lime600 : Theme.border, lineWidth: focused ? 1.5 : 1))
        .animation(.easeOut(duration: 0.15), value: focused)
        .background(shortcut)
    }

    @ViewBuilder
    private var trailing: some View {
        if !text.isEmpty {
            if let resultCount {
                Text(resultCount == 0 ? "Aucun résultat" : resultCount == 1 ? "1 résultat" : "\(resultCount) résultats")
                    .font(AppFont.font(12)).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Button { text = "" } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Effacer la recherche")
        } else if !focused {
            Keycap(label: "⌘F")
        }
    }

    /// Bouton invisible : ⌘F dans la fenêtre de Souffle, jamais ailleurs (aucune écoute globale du clavier).
    private var shortcut: some View {
        Button("Rechercher") { focused = true }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
    }

    private func escape() {
        if text.isEmpty { focused = false } else { text = "" }
    }
}
