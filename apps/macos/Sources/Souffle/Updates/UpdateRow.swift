import SouffleCore
import SwiftUI

/// Au-dessus de « Votre avis », quand une version plus récente est sortie : une ligne de la barre latérale, en citron, jamais
/// une fenêtre. Barre repliée, il reste la flèche, et son nom au survol.
struct UpdateRow: View {
    private static let title = "Mettre à jour"

    let version: AppVersion
    let collapsed: Bool
    @Binding var hoveredRow: String?
    let open: () -> Void

    var body: some View {
        let hovered = hoveredRow == Self.title
        Button(action: open) {
            HStack(spacing: 10) {
                LineIconView(icon: .arrowDown, size: 20).frame(width: 22, height: 22)
                if !collapsed {
                    Text(Self.title).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(version.description).font(AppFont.font(12, .medium)).foregroundStyle(Theme.lime700)
                }
            }
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(Theme.lime950)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 12).fill(hovered ? Theme.lime300 : Theme.lime200))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { hoveredRow = Self.title } else if hoveredRow == Self.title { hoveredRow = nil }
        }
        .overlay(alignment: .leading) {
            if collapsed, hovered { TabBubble(title: Self.title).offset(x: 52) }
        }
        .zIndex(collapsed && hovered ? 1 : 0)
        .accessibilityLabel("Mettre à jour Souffle, version \(version.description)")
    }
}
