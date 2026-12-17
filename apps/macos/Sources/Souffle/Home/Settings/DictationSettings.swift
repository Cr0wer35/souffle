import AppKit
import SouffleCore
import SwiftUI

/// Réglages › Dictée : la touche, la langue, le son, le presse-papier, puis la mise en forme.
struct DictationSettings: View {
    @Bindable var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: PaneLayout.sectionSpacing) {
            dictation
            TitledSection("Vos gestes") { DictationGestures(key: model.dictationKey.label) }
            TitledSection("Mise en forme") { formatting }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            let current = MacKeyboardConflicts.globeKeyHasAction
            // N'affecter que si ça change : @Observable notifie même à valeur égale.
            if current != model.globeKeyHasAction { model.globeKeyHasAction = current }
        }
    }

    private var dictation: some View {
        RowGroup {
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
            RowDivider()
            SettingRow(title: "Langue", detail: "La langue que vous parlez le plus souvent.") {
                SelectMenu(name: "Langue", choices: [("fr", "Français"), ("en", "Anglais"), ("", "Détection automatique")],
                           selection: model.languageCode) { model.languageCode = $0 }
            }
            RowDivider()
            SettingToggle(title: "Couper le son pendant la dictée",
                          detail: "La musique et les vidéos se taisent quand vous parlez, puis reprennent."
                              + (model.notetakerEnabled ? " Pas pendant l’enregistrement d’une réunion." : ""),
                          isOn: $model.mutesWhileDictating)
            RowDivider()
            SettingToggle(title: "Garder la dictée dans le presse-papier",
                          detail: "Après le collage, le texte reste prêt à être recollé ailleurs avec ⌘V.",
                          isOn: $model.keepsDictationInClipboard)
        }
    }

    private var formatting: some View {
        RowGroup {
            SettingToggle(title: "Mettre le texte en forme",
                          detail: model.formatsWithClaude
                              ? "Ponctuation, hésitations retirées, ton adapté à l’app\u{00A0}: direct dans Slack, soigné dans Mail, fidèle dans le terminal."
                              : "Le texte est collé tel que transcrit\u{00A0}: plus rapide, moins soigné.",
                          isOn: $model.formatsWithClaude)
            RowDivider()
            SettingRow(title: "Écriture", detail: "Rapide répond presque aussitôt\u{00A0}; Soignée prend plus de temps sur les textes longs.") {
                SelectMenu(name: "Écriture", choices: FormattingModel.allCases.map { ($0, $0.label) },
                           selection: model.formattingModel) { model.formattingModel = $0 }
                .disabled(!model.formatsWithClaude)
            }
        }
    }
}
