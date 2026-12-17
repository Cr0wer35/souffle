import SouffleCore
import SwiftUI

/// La correction en direct, proposée au lieu d'attendre dans les Réglages. Une démonstration, pas un essai : elle ne relit
/// jamais les champs de Souffle.
struct CorrectionStep: View {
    private static let demoWidth: CGFloat = 370
    private static let demoHeight: CGFloat = 102
    private static let demoScale: CGFloat = 1.45

    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(title: "Vous tapez ? Souffle relit", text: "Une faute, une pause : la correction apparaît. Une touche, et c’est corrigé.")
            demo
            HStack(spacing: 12) {
                if model.correctionIsOn {
                    Button(model.leaveTitle) { model.next(from: .correct) }.buttonStyle(PrimaryButtonStyle())
                    SuccessLine(words: "C’est activé, dans vos apps.").padding(.leading, 4)
                } else {
                    Button("Activer la correction", action: model.turnOnCorrection).buttonStyle(PrimaryButtonStyle())
                    Button("Plus tard") { model.next(from: .correct) }.buttonStyle(SecondaryButtonStyle())
                }
            }
            HStack(spacing: 8) {
                LineIconView(icon: .lock, size: 16)
                Text("Le paragraphe que vous tapez est envoyé pour être relu. Souffle ne lit jamais un champ de mot de passe.")
                    .font(AppFont.font(13)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.secondaryText)
        }
        .animation(.easeOut(duration: 0.25), value: model.correctionIsOn)
    }

    private var demo: some View {
        CorrectionDemo(mode: .suggestion, gesture: Preferences.correctionGesture, acceptsTab: !Preferences.liveCorrectionKeyTapDisabled,
                       fieldColor: Theme.surface)
            .frame(width: Self.demoWidth)
            .scaleEffect(Self.demoScale, anchor: .topLeading)
            .frame(width: Self.demoWidth * Self.demoScale, height: Self.demoHeight * Self.demoScale, alignment: .topLeading)
            .padding(26)
            .frame(maxWidth: 640, alignment: .leading)
            .surfaceCard()
    }
}
