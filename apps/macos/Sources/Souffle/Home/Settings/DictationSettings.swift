import AppKit
import SouffleCore
import SwiftUI

/// Réglages › Dictée : la touche, la langue, le son, le presse-papier, puis la mise en forme.
struct DictationSettings: View {
    @Bindable var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            dictation
            TitledSection("Mise en forme") { formatting }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            let current = MacKeyboardConflicts.globeKeyHasAction
            // N'affecter que si ça change : @Observable notifie même à valeur égale.
            if current != model.globeKeyHasAction { model.globeKeyHasAction = current }
        }
    }

    private var dictation: some View {
        SettingGroup {
            SettingRow(title: "Touche de dictée",
                       detail: "Celle que vous maintenez pour parler, dans n’importe quelle app. Les touches ⌥ et ⌘ de gauche gardent leur rôle.") {
                HStack(spacing: 8) {
                    ForEach(DictationKey.allCases, id: \.self) { key in
                        KeyChoice(label: key.label, selected: model.dictationKey == key) { model.dictationKey = key }
                    }
                }
            }
            if model.dictationKey == .fn, model.globeKeyHasAction {
                SettingWarning.globeKey
            }
            SettingDivider()
            SettingRow(title: "Langue", detail: "La langue que vous parlez le plus souvent.") {
                Picker("Langue", selection: $model.languageCode) {
                    Text("Français").tag("fr")
                    Text("Anglais").tag("en")
                    Text("Détection automatique").tag("")
                }
                .labelsHidden()
                .frame(width: 200, alignment: .trailing)
            }
            SettingDivider()
            SettingToggle(title: "Couper le son pendant la dictée",
                          detail: "La musique et les vidéos se taisent quand vous parlez, puis reprennent.",
                          isOn: $model.mutesWhileDictating)
            SettingDivider()
            SettingToggle(title: "Garder la dictée dans le presse-papier",
                          detail: "Après le collage, le texte reste prêt à être recollé ailleurs avec ⌘V.",
                          isOn: $model.keepsDictationInClipboard)
            SettingDivider()
            let key = model.dictationKey.label
            SettingRow(title: "Raccourcis",
                       detail: "\(key) maintenu\u{00A0}: dictée. Deux appuis rapides\u{00A0}: mains libres, un appui pour terminer. Dites «\u{00A0}nouvelle ligne\u{00A0}» ou «\u{00A0}nouveau paragraphe\u{00A0}» pour aller à la ligne.\n\(key) + ctrl\u{00A0}: commande. Sélectionnez un texte et dites «\u{00A0}plus court\u{00A0}», «\u{00A0}en anglais\u{00A0}»…\u{00A0}; sans sélection, «\u{00A0}écris une relance polie à Claire\u{00A0}».") {
                EmptyView()
            }
        }
    }

    private var formatting: some View {
        SettingGroup {
            SettingToggle(title: "Mettre en forme avec Claude",
                          detail: model.formatsWithClaude
                              ? "Ponctuation, hésitations retirées, ton adapté à l’app\u{00A0}: direct dans Slack, soigné dans Mail, fidèle dans le terminal."
                              : "Le texte est collé tel que transcrit, sans passer par Claude\u{00A0}: plus rapide, moins soigné.",
                          isOn: $model.formatsWithClaude)
            SettingDivider()
            SettingRow(title: "Modèle", detail: "Haiku répond en quelques centaines de millisecondes\u{00A0}; Opus soigne davantage les textes longs.") {
                Picker("Modèle", selection: $model.formattingModel) {
                    ForEach(FormattingModel.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .frame(width: 200, alignment: .trailing)
                .disabled(!model.formatsWithClaude)
            }
        }
    }
}
