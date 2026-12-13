import SouffleCore
import SwiftUI

/// La touche à maintenir pour parler : fn, ou ⌥ droite quand fn sert déjà à autre chose. ⌘ droite reste dans les Réglages.
struct KeyChoiceStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(step: .dictationKey, title: "Choisissez votre touche",
                       text: "Celle que vous maintiendrez pour parler, dans n’importe quelle app. Vous pourrez en changer dans les Réglages.")
            SettingGroup {
                SettingRow(title: "Touche de dictée",
                           detail: "fn est en bas à gauche du clavier. ⌥\u{00A0}droite est à droite de la barre d’espace\u{00A0}; celle de gauche garde son rôle.") {
                    HStack(spacing: 8) {
                        ForEach([DictationKey.fn, .rightOption], id: \.self) { key in
                            KeyChoice(label: key.label, selected: model.dictationKey == key) { model.dictationKey = key }
                        }
                    }
                }
                if model.dictationKey == .fn, model.globeKeyHasAction { SettingWarning.globeKey }
                if model.macDictationEnabled {
                    SettingWarning(message: "La Dictée de macOS est activée. Si elle se lance en même temps que Souffle, changez son raccourci.",
                                   button: ("Ouvrir les réglages Clavier", MacKeyboardConflicts.openKeyboardSettings))
                }
            }
            .frame(maxWidth: 640)
            Button("Continuer", action: model.next).buttonStyle(PrimaryButtonStyle())
        }
    }
}
