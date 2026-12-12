import SouffleCore
import SwiftUI

/// Plume › Correction : la correction en direct, allumée ou non, son mode par défaut, le mode de chaque app où vous
/// avez tapé récemment, et ce qui part où. Le contenu défile sous la phrase d'en-tête, comme Raccourcis.
struct CorrectionSection: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: 22) {
            PlumeSection.correction.description.reveal(shown)
            ScrollView {
                CorrectionContent(model: model).padding(.bottom, 8)
            }
            .scrollIndicators(.automatic)
        }
    }
}

/// Le contenu défilant de Plume › Correction ; rendu à part par `--render-screens`, qui ne dessine pas le contenu
/// d'une `ScrollView`.
struct CorrectionContent: View {
    @Bindable var model: HomeModel

    var body: some View {
        let shown = model.revealedTab == .plume
        VStack(alignment: .leading, spacing: 22) {
            SettingGroup {
                SettingRow(title: "Correction en direct",
                           detail: "Désactivée, Souffle ne lit rien de ce que vous tapez.") {
                    Toggle("Correction en direct", isOn: Binding(get: { model.liveCorrectionEnabled },
                                                                 set: { model.setLiveCorrectionEnabled($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Theme.lime600)
                }
            }
            .reveal(shown, order: 1)
            if model.liveCorrectionEnabled {
                defaultMode.reveal(shown, order: 2)
                apps.reveal(shown, order: 3)
                keptWords.reveal(shown, order: 4)
            }
            privacy.reveal(shown, order: 5)
        }
        .animation(.easeOut(duration: 0.18), value: model.liveCorrectionEnabled)
    }

    private var defaultMode: some View {
        let gesture = CorrectionGesture.for(dictationKey: model.dictationKey)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Par défaut").font(AppFont.font(15, .semibold))
            HStack(spacing: 10) {
                ForEach(CorrectionMode.offered, id: \.self) { mode in
                    ChoiceCard(title: mode.title, detail: mode.detail(gesture: gesture),
                               selected: model.correctionRules.defaultMode == mode) {
                        model.setCorrectionDefaultMode(mode)
                    }
                }
            }
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Apps récentes").font(AppFont.font(15, .semibold))
            if model.correctionApps.isEmpty {
                Text("Les apps où vous tapez apparaîtront ici, pour leur choisir un mode.")
                    .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            } else {
                SettingGroup {
                    ForEach(Array(model.correctionApps.enumerated()), id: \.element.id) { index, app in
                        if index > 0 { SettingDivider() }
                        AppModeRow(app: app, choice: model.correctionRules.choice(for: app.bundleID)) { choice in
                            model.setCorrection(choice, for: app)
                        }
                    }
                }
            }
        }
    }

    /// « Ne plus corriger » au clic droit d'un mot souligné les met ici ; une croix les rend à la correction.
    private var keptWords: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mots à laisser tels quels").font(AppFont.font(15, .semibold))
            if model.correctionKeptWords.isEmpty {
                Text("Clic droit sur un mot souligné, « Ne plus corriger » : il apparaîtra ici.")
                    .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8, alignment: .leading)],
                          alignment: .leading, spacing: 8) {
                    ForEach(model.correctionKeptWords, id: \.self) { word in
                        KeptWordChip(word: word) { model.removeKeptWord(word) }
                    }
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
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Corriger à nouveau ce mot")
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 6)
        .background(Capsule().fill(Theme.lime100))
    }
}
