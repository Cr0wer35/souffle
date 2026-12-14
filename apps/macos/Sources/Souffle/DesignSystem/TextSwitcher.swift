import SwiftUI

/// Le choix entre quelques contenus d'un même endroit (« Mes notes », « En direct ») : une icône et un mot sur un rail
/// clair. Pour les parties d'une page, avec leurs icônes animées : `SectionSwitcher`.
struct TextSwitcher<Value: Hashable>: View {
    let choices: [(value: Value, title: String, icon: LineIcon)]
    let selection: Value
    /// Posé sur un fond gris : le rail est un ton plus foncé.
    var onSurface = false
    /// Prend toute la largeur, les choix à parts égales.
    var fills = false
    let select: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { choice in
                let selected = choice.value == selection
                Button { select(choice.value) } label: {
                    HStack(spacing: 6) {
                        LineIconView(icon: choice.icon, size: 15)
                        Text(choice.title).font(AppFont.font(13, .semibold)).lineLimit(1).fixedSize()
                    }
                    .frame(maxWidth: fills ? .infinity : nil)
                    .switcherChoice(selected: selected, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .switcherRail(onSurface: onSurface)
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}
