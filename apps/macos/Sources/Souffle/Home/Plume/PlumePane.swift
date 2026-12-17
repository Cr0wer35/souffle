import SwiftUI

/// Plume : comment Souffle écrit pour vous. Vos mots, vos raccourcis et votre ton, sur une seule page.
struct PlumePane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: PaneLayout.headerSpacing) {
            PaneHeader(title: "Plume", subtitle: "Comment Souffle écrit pour vous.").reveal(shown)
            SectionSwitcher(sections: PlumeSection.allCases, selection: $model.plumeSection).reveal(shown, order: 1)
            Group {
                switch model.plumeSection {
                case .words: WordsSection(model: model)
                case .shortcuts: ShortcutsSection(model: model)
                case .tone: ToneSection(model: model)
                }
            }
            .frame(maxWidth: PaneLayout.formWidth, alignment: .leading)
            .id(model.plumeSection)
            .transition(.opacity.combined(with: .offset(y: 6)))
        }
        .animation(Motion.reveal, value: model.plumeSection)
    }
}
