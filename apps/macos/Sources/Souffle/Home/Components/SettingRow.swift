import SwiftUI

/// Une ligne de réglage : libellé et explication à gauche, contrôle aligné à droite. `icon` : devant une ligne qui
/// informe sans rien régler.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    var icon: LineIcon?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            HStack(spacing: 14) {
                if let icon {
                    LineIconView(icon: icon, size: 20).foregroundStyle(Theme.lime700).frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(AppFont.font(14, .medium))
                    if let detail {
                        // Un retour à la ligne sépare deux idées : un peu d'air entre elles.
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(detail.components(separatedBy: "\n"), id: \.self) { idea in
                                Text(idea)
                                    .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 16)
            control
        }
        .padding(.horizontal, RowDivider.inset)
        .padding(.vertical, 14)
    }
}
