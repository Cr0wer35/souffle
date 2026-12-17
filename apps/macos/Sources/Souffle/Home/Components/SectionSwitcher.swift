import SwiftUI

/// Une partie d'une page (Plume › Mots, Réglages › Dictée) : son nom et son icône.
protocol PageSection: Hashable {
    var title: String { get }
    var icon: SouffleAnimation { get }
}

/// Le choix de la partie : une pastille par partie sur un rail clair, la choisie en carte blanche, son icône animée.
struct SectionSwitcher<Section: PageSection>: View {
    let sections: [Section]
    @Binding var selection: Section

    var body: some View {
        HStack(spacing: 2) {
            ForEach(sections, id: \.self) { section in
                let selected = section == selection
                Button { selection = section } label: {
                    HStack(spacing: 8) {
                        AnimationView(animation: section.icon, playback: .toggle(on: selected))
                            .frame(width: 20, height: 20)
                        Text(section.title).font(AppFont.font(14, .semibold)).lineLimit(1).fixedSize()
                    }
                    .switcherChoice(selected: selected, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .switcherRail()
        .animation(.easeOut(duration: 0.15), value: selection)
    }
}
