import SouffleCore
import SwiftUI

/// Tout est prêt : ce qui reste à découvrir, en trois cartes, puis, avec un compte, « Comment avez-vous connu Souffle ? ».
struct DoneStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top, spacing: 0) {
                StepHeader(title: "Souffle est prêt",
                           text: "Maintenez \(model.dictationKey.label) dans n’importe quelle app. Il vous reste à découvrir :")
                Spacer(minLength: 0)
                AnimationView(animation: .mascotHappy, playback: .once).frame(width: 96, height: 96)
            }
            .frame(maxWidth: 640)
            HStack(spacing: 14) {
                if Preferences.canRecordMacSound { card(.iconMeetings, "Réunions", "Souffle écoute et écrit le compte rendu.") }
                card(.iconStyle, "Plume", "Vos mots, vos raccourcis, votre ton.")
                card(.iconInsights, "Progression", "Votre série, vos badges.")
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 640)
            if model.asksHeardFrom { HeardFromQuestion(model: model).frame(maxWidth: 640, alignment: .leading) }
            // L'ouverture avec le Mac s'allume d'elle-même (macOS le signale) ; elle se change dans Réglages › Avancé.
            Button("Commencer", action: model.finish).buttonStyle(PrimaryButtonStyle())
        }
    }

    private func card(_ icon: SouffleAnimation, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AnimationView(animation: icon, playback: .once).frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(AppFont.font(15, .semibold)).foregroundStyle(Theme.ink)
                Text(detail).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surfaceCard()
        .accessibilityElement(children: .combine)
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
