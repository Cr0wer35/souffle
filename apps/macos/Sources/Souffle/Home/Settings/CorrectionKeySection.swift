import SouffleCore
import SwiftUI

/// Réglages › Correction : la touche qui corrige, et Tab.
struct CorrectionKeySection: View {
    @Bindable var model: HomeModel

    private var form: CorrectionKeyForm { model.correctionKeyForm }

    var body: some View {
        RowGroup {
            SettingRow(title: "Touche de correction", detail: detail) {
                HStack(spacing: 8) {
                    ForEach(CorrectionGesture.singleKeys.filter { $0.keyCode != model.dictationKey.keyCode }, id: \.self) { key in
                        KeyChoice(label: key.label, selected: model.correctionGesture == key) { choose(key) }
                    }
                    own
                }
            }
            if let warning { SettingWarning(message: warning) }
            RowDivider()
            SettingToggle(title: "Tab corrige aussi",
                          detail: "Seulement quand une correction est affichée. Le reste du temps, Tab garde son rôle.",
                          isOn: Binding(get: { model.correctionAcceptsTab }, set: { model.setCorrectionTab($0) }))
        }
        .onDisappear { form.stop() }
    }

    /// La combinaison choisie, ou « Autre… ». Un clic en fait taper une autre.
    private var own: some View {
        let keys = model.correctionGesture.combination
        return KeyChoice(label: form.isRecording ? "Tapez-la…" : keys?.label ?? "Autre…", selected: form.isRecording || keys != nil) {
            form.record(taken: SearchShortcut.allCases.map(\.keys) + GlobalHotKey.usedByMacOS) { choose(.combination($0)) }
        }
    }

    private var detail: String {
        form.isRecording ? "Deux touches parmi ⌃ ⌥ ⇧ ⌘, dont ⌃ ou ⌘, et une lettre. Échap pour annuler."
            : "Elle applique la correction affichée. Sur demande, elle la lance."
    }

    private var warning: String? {
        switch form.refusal {
        case .needsTwoModifiers: "Il faut deux touches parmi ⌃ ⌥ ⇧ ⌘, dont ⌃ ou ⌘\u{00A0}: avec une seule, vos apps perdraient un de leurs raccourcis."
        case .unusableKey: "Cette touche a déjà son rôle partout. Choisissez une lettre, un chiffre ou Espace."
        case .taken: "macOS ou Souffle s’en sert déjà. Choisissez-en une autre."
        case nil where model.correctionKeyRefused:
            "\(model.correctionGesture.label) est déjà pris par une autre app. Choisissez-en une autre."
        case nil: nil
        }
    }

    private func choose(_ key: CorrectionGesture) {
        form.stop()
        model.setCorrectionKey(key)
    }
}
