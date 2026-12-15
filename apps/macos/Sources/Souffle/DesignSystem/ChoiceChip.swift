import SwiftUI

/// Une pastille à choisir, vert tendre une fois choisie : les filtres des réunions, la question de fin de configuration.
/// Sur le fond gris d'une page (`onSurface`), elle est blanche pour se voir.
struct ChoiceChip: View {
    let title: String
    let selected: Bool
    var onSurface = false
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Text(title).font(AppFont.font(13, selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.lime950 : Theme.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, 12).frame(height: 30)
                .background(Capsule().fill(selected ? Theme.lime200 : onSurface ? Color.white : Theme.surface))
                .overlay(Capsule().strokeBorder(onSurface && !selected ? Theme.border : Color.clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
