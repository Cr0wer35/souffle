import SouffleCore
import SwiftUI

/// Tout est prêt : ce que Souffle sait faire d'autre, en trois lignes, puis, avec un compte, « Comment avez-vous connu
/// Souffle ? ». Plume n'y est plus (2026-12-15) : la question n'aurait pas tenu dans la fenêtre.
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
                SettingRow(title: "Correction en direct",
                           detail: "Souffle relit aussi ce que vous tapez. À allumer dans les Réglages.") {
                    icon(.iconCorrection)
                }
            }
            .frame(maxWidth: 640)
            if model.asksHeardFrom { HeardFromQuestion(model: model).frame(maxWidth: 640, alignment: .leading) }
            // L'ouverture avec le Mac s'allume d'elle-même (macOS le signale) ; elle se change dans Réglages › Avancé.
            Button("Commencer", action: model.finish).buttonStyle(PrimaryButtonStyle())
        }
    }

    private func icon(_ animation: SouffleAnimation) -> some View {
        AnimationView(animation: animation, playback: .once).frame(width: 28, height: 28)
    }
}

/// « Comment avez-vous connu Souffle ? » : facultative, une ligne de pastilles. « Autre » ouvre un champ d'une ligne, dont
/// les mots partent à Entrée, en le quittant, ou avec « Commencer ».
private struct HeardFromQuestion: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Comment avez-vous connu Souffle\u{00A0}?").font(AppFont.font(14, .semibold)).foregroundStyle(Theme.ink)
                Text("Facultatif").font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            FlowLayout(spacing: 8) {
                ForEach(HeardFrom.Source.allCases, id: \.self) { source in
                    ChoiceChip(title: source.label, selected: model.heardFrom == source, onSurface: true) { model.choose(source) }
                }
                if model.heardFrom == .other {
                    TextField(text: $model.heardFromWords, prompt: Text.fieldExample("Précisez")) { Text("Autre") }
                        .onSubmit(model.sendHeardFromWords)
                        .focusedOnAppear(onLeave: model.sendHeardFromWords)
                        .textFieldStyle(.plain).font(AppFont.font(13))
                        .padding(.horizontal, 12).frame(width: 200, height: 30)
                        .background(Capsule().fill(Color.white))
                        .overlay(Capsule().strokeBorder(Theme.border))
                }
            }
        }
    }
}

private extension HeardFrom.Source {
    var label: String {
        switch self {
        case .google: "Google"
        case .wordOfMouth: "Un proche ou un collègue"
        case .linkedin: "LinkedIn"
        case .article: "Un article ou un blog"
        case .association: "Une association ou un professionnel de santé"
        case .other: "Autre"
        }
    }
}
