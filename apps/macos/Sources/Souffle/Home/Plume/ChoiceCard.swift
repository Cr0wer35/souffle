import SwiftUI

/// Une carte de choix : un titre, ce qui montre le choix (un exemple de ton, un mode de correction en action), une
/// coche citron quand elle est choisie.
struct ChoiceCard<Example: View>: View {
    let title: String
    let selected: Bool
    /// Entre le titre et l'exemple.
    var spacing: CGFloat = 6
    let select: () -> Void
    @ViewBuilder let example: Example

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: spacing) {
                Text(title).font(AppFont.font(13, .semibold)).foregroundStyle(Theme.ink)
                example
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: CardCorner.standard).fill(selected ? Theme.lime50 : .white))
            .overlay(RoundedRectangle(cornerRadius: CardCorner.standard).strokeBorder(selected ? Theme.lime400 : Theme.border, lineWidth: selected ? 1.5 : 1))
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
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.easeOut(duration: 0.15), value: selected)
    }
}

extension ChoiceCard where Example == ChoiceDetail {
    init(title: String, detail: String, selected: Bool, select: @escaping () -> Void) {
        self.init(title: title, selected: selected, select: select) { ChoiceDetail(text: detail) }
    }
}

struct ChoiceDetail: View {
    let text: String

    var body: some View {
        Text(text).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            .lineLimit(2).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
