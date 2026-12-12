import SwiftUI

/// Une carte de choix de Plume (un ton, un mode de correction) : titre, une ligne d'exemple, coche citron quand elle
/// est choisie.
struct ChoiceCard: View {
    let title: String
    let detail: String
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
                Text(detail).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                    .lineLimit(2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 16).fill(selected ? Theme.lime50 : .white))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? Theme.lime400 : Theme.border, lineWidth: selected ? 1.5 : 1))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15)).foregroundStyle(Theme.lime600)
                        .padding(10)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}
