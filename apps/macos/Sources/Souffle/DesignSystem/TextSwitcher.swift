import SwiftUI

/// Le choix entre deux ou trois contenus d'un même endroit (« Mes notes », « En direct ») : du texte seul sur un rail
/// clair. Pour les parties d'une page, avec leurs icônes : `SectionSwitcher`.
struct TextSwitcher<Value: Hashable>: View {
    let choices: [(value: Value, title: String)]
    /// Nil : aucun n'est choisi (une réponse est montrée à leur place).
    let selection: Value?
    let select: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { choice in
                let selected = choice.value == selection
                Button { select(choice.value) } label: {
                    Text(choice.title).font(AppFont.font(13, .semibold)).lineLimit(1).fixedSize()
                        .switcherChoice(selected: selected, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .switcherRail()
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}
