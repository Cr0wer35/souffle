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
        HStack(spacing: 4) {
            ForEach(sections, id: \.self) { section in
                let selected = section == selection
                Button { selection = section } label: {
                    HStack(spacing: 8) {
                        AnimationView(animation: section.icon, playback: .toggle(on: selected))
                            .frame(width: 20, height: 20)
                        Text(section.title).font(AppFont.font(14, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Theme.ink : Theme.secondaryText)
                            .lineLimit(1).fixedSize()
                    }
                    .padding(.horizontal, 14).frame(height: 38)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 10).fill(Color.white)
                                .shadow(color: Theme.lime950.opacity(0.08), radius: 6, y: 2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 13).fill(Theme.surface))
        .animation(.easeOut(duration: 0.18), value: selection)
    }
}
