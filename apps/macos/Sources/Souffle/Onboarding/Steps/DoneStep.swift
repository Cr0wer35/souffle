import SouffleCore
import SwiftUI

/// Tout est prêt : ce que Souffle sait faire d'autre, en trois lignes.
struct DoneStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 0) {
                StepHeader(step: .done, title: "Souffle est prêt",
                           text: "Maintenez \(model.dictationKey.label) dans n’importe quelle app et parlez. Et quand vous voudrez aller plus loin\u{00A0}:")
                Spacer(minLength: 0)
                AnimationView(animation: .mascotHappy, playback: .once).frame(width: 110, height: 110)
            }
            .frame(maxWidth: 640)
            SettingGroup {
                SettingRow(title: "Retrouvez tout",
                           detail: "Vos dictées et les pages de Souffle, depuis n’importe quelle app.") {
                    Keycap(label: SearchShortcut.stored.label)
                }
                SettingDivider()
                SettingRow(title: "Plume",
                           detail: "Vos mots, vos raccourcis et votre ton.") {
                    icon(.iconStyle)
                }
                SettingDivider()
                SettingRow(title: "Correction en direct",
                           detail: "Souffle relit aussi ce que vous tapez. À allumer dans les Réglages.") {
                    icon(.iconCorrection)
                }
                SettingDivider()
                SettingRow(title: "\(DailyGoal.defaultTarget)\u{00A0}mots par jour",
                           detail: "Votre objectif du jour. Atteignez-le plusieurs jours de suite pour garder votre série.") {
                    icon(.goalCheck)
                }
            }
            .frame(maxWidth: 640)
            Button("Commencer", action: model.finish).buttonStyle(PrimaryButtonStyle(accent: true))
        }
    }

    private func icon(_ animation: SouffleAnimation) -> some View {
        AnimationView(animation: animation, playback: .once).frame(width: 28, height: 28)
    }
}
