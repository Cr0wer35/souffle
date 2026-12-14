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
                TitledSection("Apps récentes") { apps }
                TitledSection("Mots à laisser tels quels") { keptWords }
            }
            privacy
        }
        .animation(.easeOut(duration: 0.18), value: model.liveCorrectionEnabled)
    }

    private var defaultMode: some View {
        let gesture = CorrectionGesture.for(dictationKey: model.dictationKey)
        let acceptsTab = !Preferences.liveCorrectionKeyTapDisabled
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
                    KeptWordChip(word: word) { model.removeKeptWord(word) }
                }
            }
        }
    }

    private var privacy: some View {
        Text("Ce qui est envoyé\u{00A0}: le paragraphe en cours, à Claude (Anthropic), après une pause de frappe ou quand vous le demandez. Jamais un champ de mot de passe ni un gestionnaire de mots de passe. Pas de terminal ni d’éditeur de code, sauf si vous leur choisissez un mode. Les mots appris restent sur ce Mac, et partent quand vous effacez l’historique.")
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
            Picker(app.name, selection: Binding(get: { choice }, set: { select($0) })) {
                ForEach(AppChoice.all, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .frame(width: 180, alignment: .trailing)
        }
    }
}

/// Un mot à laisser tel quel, et sa croix.
private struct KeptWordChip: View {
    let word: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(word).font(AppFont.font(13, .medium)).foregroundStyle(Theme.lime950).lineLimit(1)
            Button(action: remove) {
                LineIconView(icon: .close, size: 12, weight: 2.6).foregroundStyle(Theme.secondaryText)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Corriger à nouveau ce mot")
            .accessibilityLabel("Corriger à nouveau ce mot")
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 6)
        .background(Capsule().fill(Theme.lime100))
    }
}
