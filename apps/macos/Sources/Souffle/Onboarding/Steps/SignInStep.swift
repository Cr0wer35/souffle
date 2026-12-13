import SwiftUI

/// L'adresse e-mail, puis le lien ou le code : le même formulaire que Réglages › Compte.
struct SignInStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(step: .signIn, title: "Votre e-mail, et c’est parti",
                       text: "15\u{00A0}jours d’essai, sans mot de passe ni carte bancaire. Votre voix part chez ElevenLabs pour être transcrite\u{00A0}; le texte passe par notre serveur, qui ne le garde pas, pour être mis en forme par Claude, chez Anthropic.")
            AccountSection(model: model.account)
                .frame(maxWidth: 640)
            if model.isDone(.signIn) {
                Button("Continuer", action: model.next).buttonStyle(PrimaryButtonStyle())
            } else {
                Button("J’ai déjà mes clés ElevenLabs et Anthropic", action: model.openOwnKeys)
                    .buttonStyle(.plain)
                    .font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime700)
            }
        }
    }
}
