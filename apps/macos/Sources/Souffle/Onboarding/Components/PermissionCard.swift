import AppKit
import SwiftUI

struct PermissionCard<Action: View>: View {
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: granted ? "checkmark" : symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(granted ? Theme.lime950 : Theme.lime700)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: granted)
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
        .frame(maxWidth: 640)
        .surfaceCard(cornerRadius: 20, highlighted: granted)
        .animation(.spring(duration: 0.4), value: granted)
    }
}
