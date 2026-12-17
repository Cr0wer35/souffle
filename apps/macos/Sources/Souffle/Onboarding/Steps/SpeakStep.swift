import SouffleCore
import SwiftUI

/// La première dictée, dans un champ qui a déjà le clavier. La touche se choisit ici : fn, ou ⌥ droite quand fn sert déjà
/// à autre chose. ⌘ droite reste dans les Réglages.
struct SpeakStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(title: "Maintenez \(model.dictationKey.label) et parlez", text: "Puis relâchez : votre texte s’écrit juste en dessous.")
            VStack(alignment: .leading, spacing: 16) {
                keys
                if model.dictationKey == .fn, model.globeKeyHasAction { SettingWarning.globeKey.standingAlone }
                if model.macDictationConflicts { SettingWarning.macDictation.standingAlone }
            }
            .frame(maxWidth: 640)
            TrialField(text: $model.spokenText, example: "« Bonjour Claire, on se voit demain à 15 h ? »")
            HStack(spacing: 16) {
                Button("Continuer") { model.next(from: .speak) }.buttonStyle(PrimaryButtonStyle())
                if model.hasSpoken { SuccessLine(words: "C’est écrit. Ce sera pareil dans toutes vos apps.") }
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.hasSpoken)
    }

    private var keys: some View {
        HStack(spacing: 20) {
            PressingKeycap(label: model.dictationKey.label)
            PillPreview()
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Text("Votre touche").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText).padding(.trailing, 4)
                ForEach([DictationKey.fn, .rightOption], id: \.self) { key in
                    KeyChoice(label: key.label, selected: model.dictationKey == key) { model.dictationKey = key }
                }
            }
        }
    }
}
