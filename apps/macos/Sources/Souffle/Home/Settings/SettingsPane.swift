import SwiftUI

/// Réglages : un onglet par module, sur le même modèle que Plume.
struct SettingsPane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .settings
        VStack(alignment: .leading, spacing: PaneLayout.headerSpacing) {
            PaneHeader(title: "Réglages", subtitle: "Souffle, à votre façon.").reveal(shown)
            SectionSwitcher(sections: SettingsSection.available(account: model.offersAccount),
                            selection: $model.settingsSection)
                .reveal(shown, order: 1)
            ScrollIfLive {
                SettingsContent(model: model).padding(.bottom, 8)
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
            case .account:
                VStack(alignment: .leading, spacing: 16) {
                    PlanSection(model: model)
                    AccountSection(model: model.account, withdrawable: withdrawable,
                                   isRefundPending: model.billing.billing?.refund?.isPending == true)
                }
            case .advanced: AdvancedSettings(model: model, keys: model.keys)
            }
        }
        .frame(maxWidth: PaneLayout.formWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var withdrawable: AccountSection.Withdrawable? {
        guard let billing = model.billing.billing, billing.withdrawUntil != nil, let cents = billing.refundCents else { return nil }
        return AccountSection.Withdrawable(cents: cents) { model.leaving.open(.withdraw) }
    }
}
