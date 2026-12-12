import SwiftUI

/// Fenêtre principale, d'après la maquette « Fenêtre principale et réglages ».
/// Seuls les onglets dont la fonction existe sont affichés.
struct HomeView: View {
    @Bindable var model: HomeModel

    var body: some View {
        HStack(spacing: 0) {
            HomeSidebar(model: model)
            Group {
                switch model.tab {
                case .home: HomePane(model: model)
                case .insights: InsightsPane(model: model)
                case .dictionary: DictionaryPane(model: model)
                case .snippets: SnippetsPane(model: model)
                case .style: StylePane(model: model)
                case .scratchpad: ScratchpadPane(model: model)
                case .settings: SettingsPane(model: model)
                case .privacy: PrivacyPane(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 44)
            .padding(.top, 48)
            .padding(.bottom, 32)
            .transition(.opacity)
            .id(model.tab)
            .task(id: model.tab) { await model.replayReveal() }
        }
        .frame(width: 1000, height: 660)
        .background(Color.white)
        .animation(.easeOut(duration: 0.2), value: model.tab)
    }
}
