import SwiftUI

/// Une touche proposée comme touche de dictée, dessinée en touche de clavier ; la choisie est enfoncée.
struct KeyChoice: View {
    let label: String
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Text(label)
                .font(AppFont.font(14, .semibold))
                .lineLimit(1).fixedSize()
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .frame(minWidth: 48)
                .frame(height: 40)
                // Ombre sur le fond seul : sur le texte, elle le dédoublerait.
                .background(
                    RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.lime200 : Color.white)
                        .shadow(color: .black.opacity(selected ? 0.02 : 0.12), radius: selected ? 1 : 0, y: selected ? 1 : 3)
                )
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Theme.lime600 : Theme.border))
                .offset(y: selected ? 2 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
