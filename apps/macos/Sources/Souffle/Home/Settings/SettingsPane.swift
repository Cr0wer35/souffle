import SwiftUI

/// Réglages : un onglet par module, sur le même modèle que Plume.
struct SettingsPane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .settings
        VStack(alignment: .leading, spacing: 22) {
            PaneHeader(title: "Réglages", subtitle: "Souffle, à votre façon.").reveal(shown)
            SectionSwitcher(sections: SettingsSection.available(account: model.offersAccount),
                            selection: $model.settingsSection)
                .reveal(shown, order: 1)
            ScrollIfLive {
                // 1 point : le défilement couperait le filet des cartes.
                SettingsContent(model: model).padding(1).padding(.bottom, 8)
            }
            .id(model.settingsSection)
            .transition(.opacity.combined(with: .offset(y: 6)))
            .reveal(shown, order: 2)
        }
        .animation(Motion.reveal, value: model.settingsSection)
        // Les enregistrements ont pu changer ce qu'on sait du son du Mac.
        .onAppear { model.systemAudioAccess = Preferences.systemAudioAccess }
    }
}

/// Le contenu de l'onglet choisi ; rendu à part, en entier, par `ScreenRenderer`.
struct SettingsContent: View {
    let model: HomeModel

    var body: some View {
        Group {
            switch model.settingsSection {
            case .dictation: DictationSettings(model: model)
            case .correction: CorrectionSettings(model: model)
            case .meetings: MeetingsSettings(model: model)
            case .account: AccountSection(model: model.account)
            case .advanced: AdvancedSettings(model: model, keys: model.keys)
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
