import SwiftUI

/// Une ligne de réglage : libellé et explication à gauche, contrôle aligné à droite.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(AppFont.font(14, .medium))
                if let detail {
                    Text(detail)
                        .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            control
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}

/// Lignes de réglage regroupées dans une carte ; `SettingDivider` les sépare.
struct SettingGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .surfaceCard()
    }
}

/// Filet entre deux lignes d'un `SettingGroup`.
struct SettingDivider: View {
    var body: some View {
        Rectangle().fill(Theme.border).frame(height: 1).padding(.leading, 18)
    }
}
