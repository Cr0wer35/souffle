import SwiftUI

/// Étiquette d'une ligne : l'app d'une dictée, le service ou l'état d'une réunion. Grise pour situer ; la couleur est
/// gardée pour un état.
struct Tag: View {
    let text: String
    var style: Style = .neutral
    var icon: String?
    /// Coupe un texte trop long pour sa colonne, au lieu de déborder.
    var truncates = false

    enum Style {
        case neutral, lime, red, amber

        var fill: Color {
            switch self {
            case .neutral: Theme.surface
            case .lime: Theme.lime100
            case .red: StatusColors.redSoft
            case .amber: StatusColors.amberSoft
            }
        }

        var ink: Color {
            switch self {
            case .neutral: Theme.secondaryText
            case .lime: Theme.lime950
            case .red: StatusColors.red
            case .amber: StatusColors.amberText
            }
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
            Text(text).lineLimit(1)
        }
        .font(AppFont.font(11, .semibold)).foregroundStyle(style.ink)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(style.fill))
        .fixedSize(horizontal: !truncates, vertical: true)
    }
}
