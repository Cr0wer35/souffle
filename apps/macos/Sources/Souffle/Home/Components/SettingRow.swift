import SwiftUI

/// Une ligne de réglage : libellé et explication à gauche, contrôle aligné à droite. `symbol` : devant une ligne qui
/// informe sans rien régler.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    var symbol: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            HStack(spacing: 14) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.lime700)
                        .frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(AppFont.font(14, .medium))
                    if let detail {
                        Text(detail)
                            .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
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
