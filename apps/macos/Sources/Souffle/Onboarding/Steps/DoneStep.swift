import SouffleCore
import SwiftUI

/// Tout est prêt : ce que Souffle sait faire d'autre, en trois lignes.
struct DoneStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 0) {
                StepHeader(title: "Souffle est prêt",
                           text: "Maintenez \(model.dictationKey.label) dans n’importe quelle app et parlez. Et quand vous voudrez aller plus loin\u{00A0}:")
                Spacer(minLength: 0)
                AnimationView(animation: .mascotHappy, playback: .once).frame(width: 110, height: 110)
            }
            .frame(maxWidth: 640)
            RowGroup {
                SettingRow(title: "Faites réécrire un texte",
                           detail: "Sélectionnez-le, maintenez la touche et dites «\u{00A0}plus court\u{00A0}» ou «\u{00A0}en anglais\u{00A0}».") {
                    Keycap(label: model.dictationKey.label)
                }
                RowDivider()
                SettingRow(title: "Retrouvez tout",
                           detail: "Vos dictées et les pages de Souffle, dans la fenêtre de Souffle.") {
                    Keycap(label: "⌘K")
                }
                RowDivider()
                SettingRow(title: "Plume",
                           detail: "Vos mots, vos raccourcis et votre ton.") {
                    icon(.iconStyle)
                }
                RowDivider()
                SettingRow(title: "Correction en direct",
                           detail: "Souffle relit aussi ce que vous tapez. À allumer dans les Réglages.") {
                    icon(.iconCorrection)
                }
            }
            .frame(maxWidth: 640)
            HStack(spacing: 24) {
                Button("Commencer", action: model.finish).buttonStyle(PrimaryButtonStyle())
                HStack(spacing: 12) {
                    Toggle("Ouvrir Souffle au démarrage du Mac", isOn: $model.opensAtLogin).toggleStyle(.souffle)
                    Text("Ouvrir Souffle au démarrage du Mac").font(AppFont.font(14, .medium)).accessibilityHidden(true)
                }
            }
        }
    }

    private func icon(_ animation: SouffleAnimation) -> some View {
        AnimationView(animation: animation, playback: .once).frame(width: 28, height: 28)
    }
}
