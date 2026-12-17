import AppKit
import SwiftUI

struct PermissionCard<Action: View>: View {
    let icon: LineIcon
    let title: String
    let detail: String
    let granted: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: 18) {
            LineIconView(icon: granted ? .check : icon, size: 27, weight: granted ? 2.6 : 2)
                .foregroundStyle(granted ? Theme.lime950 : Theme.lime700)
                .id(granted)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
                .frame(width: 54, height: 54)
                .background(RoundedRectangle(cornerRadius: 15).fill(granted ? Theme.lime400 : Theme.lime100))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(AppFont.font(16, .semibold))
                Text(detail).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            action()
        }
        .padding(22)
        .surfaceCard( highlighted: granted)
        .animation(.spring(duration: 0.4), value: granted)
    }
}
