import SouffleCore
import SwiftUI

/// Réglages › Correction : la correction en direct, allumée ou non, son mode par défaut, le mode de chaque app où vous
/// avez tapé récemment, et ce qui part où.
struct CorrectionSettings: View {
    @Bindable var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: PaneLayout.sectionSpacing) {
            RowGroup {
                SettingToggle(title: "Correction en direct",
                              detail: model.liveCorrectionEnabled
                                  ? "Pendant que vous tapez, Souffle relit le paragraphe en cours et propose ses corrections, dans le mode choisi pour chaque app."
                                  : "Pendant que vous tapez, Souffle peut relire le paragraphe en cours et proposer ses corrections. Désactivée, il ne lit rien de ce que vous tapez.",
                              isOn: Binding(get: { model.liveCorrectionEnabled },
                                            set: { model.setLiveCorrectionEnabled($0) }))
            }
            if model.liveCorrectionEnabled {
                TitledSection("Par défaut") { defaultMode }
                TitledSection("Votre touche") { CorrectionKeySection(model: model) }
                TitledSection("Ce que Souffle corrige") { scope }
                TitledSection("Sur un texte sélectionné") { selection }
                TitledSection("Apps récentes") { apps }
                TitledSection("Mots à laisser tels quels") { keptWords }
            }
            privacy
        }
        .animation(.easeOut(duration: 0.18), value: model.liveCorrectionEnabled)
    }

    private var defaultMode: some View {
        let gesture = model.correctionGesture
        let acceptsTab = model.correctionAcceptsTab
        return HStack(spacing: 10) {
            ForEach(CorrectionMode.offered, id: \.self) { mode in
                let selected = model.correctionRules.defaultMode == mode
                ChoiceCard(title: mode.title, selected: selected, spacing: 10) {
                    model.setCorrectionDefaultMode(mode)
                } example: {
                    CorrectionDemo(mode: mode, gesture: gesture, acceptsTab: acceptsTab,
                                   fieldColor: selected ? .white : Theme.surface)
                }
                // Le mode en mots, pour VoiceOver et au survol.
                .accessibilityLabel("\(mode.title). \(mode.detail(gesture: gesture, acceptsTab: acceptsTab))")
                .help(mode.detail(gesture: gesture, acceptsTab: acceptsTab))
            }
        }
    }

    private var scope: some View {
        RowGroup {
            SettingRow(title: "Les fautes", detail: "Orthographe, accords, conjugaison, accents. Vos mots et votre ton restent les vôtres.") {
                Tag(text: "Toujours", style: .lime)
            }
            RowDivider()
            SettingToggle(title: "La ponctuation, même dans les messages",
                          detail: "«\u{00A0}tu viens demain\u{00A0}» devient «\u{00A0}Tu viens demain\u{00A0}?\u{00A0}».",
                          isOn: extra(.punctuation))
            RowDivider()
            SettingToggle(title: "Le «\u{00A0}ne\u{00A0}» oublié",
                          detail: "«\u{00A0}j’ai pas fini\u{00A0}» devient «\u{00A0}je n’ai pas fini\u{00A0}».",
                          isOn: extra(.negation))
        }
    }

    private func extra(_ extra: CorrectionExtras) -> Binding<Bool> {
        Binding(get: { model.correctionExtras.contains(extra) }, set: { model.setCorrectionExtra(extra, on: $0) })
    }

    /// Les consignes ne servent que là : pendant la frappe, elles réécriraient des phrases que personne n'a demandé de changer.
    private var selection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sélectionnez un texte et appuyez sur \(model.correctionGesture.label)\u{00A0}: Souffle vous montre ses corrections, la même touche les applique.")
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            TextField(text: $model.correctionInstructions, prompt: Text.fieldExample("Vos consignes\u{00A0}: toujours vouvoyer, éviter les mots anglais…"),
                      axis: .vertical) { Text("Vos consignes") }
                .textFieldStyle(.plain).font(AppFont.font(14))
                .lineLimit(1...4)
                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
        }
    }

    @ViewBuilder private var apps: some View {
        if model.correctionApps.isEmpty {
            Text("Les apps où vous tapez apparaîtront ici, pour leur choisir un mode.")
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        } else {
            RowGroup {
                ForEach(Array(model.correctionApps.enumerated()), id: \.element.id) { index, app in
                    if index > 0 { RowDivider() }
                    AppModeRow(app: app, choice: model.correctionRules.choice(for: app.bundleID)) { choice in
                        model.setCorrection(choice, for: app)
                    }
                }
            }
        }
    }

    /// « Ne plus corriger » au clic droit d'un mot souligné les met ici ; une croix les rend à la correction.
    @ViewBuilder private var keptWords: some View {
        if model.correctionKeptWords.isEmpty {
            Text("Clic droit sur un mot souligné, «\u{00A0}Ne plus corriger\u{00A0}»\u{00A0}: il apparaîtra ici.")
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        } else {
            FlowLayout {
                ForEach(model.correctionKeptWords, id: \.self) { word in
                    RemovableChip(text: word, removal: "Corriger à nouveau ce mot") { model.removeKeptWord(word) }
                }
            }
        }
    }

    private var privacy: some View {
        Text("Ce qui est envoyé\u{00A0}: le paragraphe en cours, après une pause de frappe ou quand vous le demandez, et le texte sélectionné que vous faites corriger. Jamais un champ de mot de passe ni un gestionnaire de mots de passe. Pas de terminal ni d’éditeur de code, sauf si vous leur choisissez un mode. Les mots appris restent sur ce Mac, et partent quand vous effacez l’historique.")
            .font(AppFont.font(12.5)).foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Une app récente et son mode, choisi parmi les quatre ou « Jamais ».
private struct AppModeRow: View {
    let app: RecentApp
    let choice: AppChoice
    let select: (AppChoice) -> Void

    var body: some View {
        SettingRow(title: app.name) {
            SelectMenu(name: app.name, choices: AppChoice.all.map { ($0, $0.title) }, selection: choice, select: select)
        }
    }
}
