import SouffleCore
import SwiftUI

/// Changer un texte à la voix : il est déjà là, déjà sélectionné, il ne reste qu'à parler.
struct RewriteStep: View {
    private static let examples = ["plus court", "plus poli", "traduis en anglais"]

    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(title: "Changez un texte à la voix",
                       text: "Ce texte est sélectionné. Maintenez \(model.dictationKey.label) et dites par exemple :")
            HStack(spacing: 10) {
                PressingKeycap(label: model.dictationKey.label)
                ForEach(Self.examples, id: \.self) { words in
                    Text("« \(words) »").font(AppFont.font(15, .semibold)).foregroundStyle(Theme.lime950)
                        .padding(.horizontal, 16).frame(height: 40)
                        .background(Capsule().fill(Theme.lime200))
                }
            }
            TrialField(text: $model.rewriteText, selectsAll: model.rewrite == .waiting)
            if model.rewritingIsOff {
                SettingWarning(message: "La mise en forme est éteinte : rallumez-la dans Réglages, Dictée, pour réécrire un texte.")
                    .standingAlone.frame(maxWidth: 640)
            }
            HStack(spacing: 16) {
                Button(model.leaveTitle) { model.next(from: .rewrite) }.buttonStyle(PrimaryButtonStyle())
                switch model.rewrite {
                case .waiting: EmptyView()
                case .rewritten:
                    SuccessLine(words: "C’est réécrit.")
                    again
                case .missed:
                    Text("Le texte n’a pas été réécrit.").font(AppFont.font(14)).foregroundStyle(Theme.secondaryText)
                    again
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.rewrite)
    }

    private var again: some View {
        Button("Remettre le texte", action: model.putSampleBack).buttonStyle(SecondaryButtonStyle(size: .row))
    }
}
