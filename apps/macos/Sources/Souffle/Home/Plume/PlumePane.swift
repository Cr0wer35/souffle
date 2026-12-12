import SwiftUI

/// Plume : comment Souffle écrit pour vous. Vos mots, vos raccourcis et votre ton, sur une seule page.
struct PlumePane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "Plume", subtitle: "Comment Souffle écrit pour vous.").reveal(shown)
            PlumeSwitcher(selection: $model.plumeSection).reveal(shown, order: 1)
            Group {
                switch model.plumeSection {
                case .words: WordsSection(model: model)
                case .shortcuts: ShortcutsSection(model: model)
                case .tone: ToneSection(model: model)
                case .correction: CorrectionSection(model: model)
                }
            }
            .id(model.plumeSection)
            .transition(.opacity.combined(with: .offset(y: 6)))
        }
        .animation(Motion.reveal, value: model.plumeSection)
    }
}

/// Le choix de la partie : une pastille par partie sur un rail clair, la choisie en carte blanche, son icône animée.
private struct PlumeSwitcher: View {
    @Binding var selection: PlumeSection

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PlumeSection.allCases, id: \.self) { section in
                let selected = section == selection
                Button { selection = section } label: {
                    HStack(spacing: 8) {
                        AnimationView(animation: section.icon, playback: .toggle(on: selected))
                            .frame(width: 20, height: 20)
                        Text(section.title).font(AppFont.font(14, selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Theme.ink : Theme.secondaryText)
                    }
                    .padding(.horizontal, 16).frame(height: 38)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 10).fill(Color.white)
                                .shadow(color: Theme.lime950.opacity(0.08), radius: 6, y: 2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 13).fill(Theme.surface))
        .animation(.easeOut(duration: 0.18), value: selection)
    }
}
