import SwiftUI

/// De quoi dicter : un compte Souffle (le même formulaire que Réglages › Compte), ou ses propres clés tant que Souffle n'a
/// pas de serveur.
struct SignInStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if model.offersAccount { account } else { ownKeys }
            if model.isDone(.signIn) {
                Button("Continuer", action: model.next).buttonStyle(PrimaryButtonStyle())
            } else if model.offersAccount {
                Button("J’ai déjà mes clés ElevenLabs et Anthropic", action: model.openOwnKeys)
                    .buttonStyle(.plain)
                    .font(AppFont.font(13, .semibold)).foregroundStyle(Theme.lime700)
            }
        }
    }

    @ViewBuilder
    private var account: some View {
        StepHeader(step: .signIn, title: "Votre e-mail, et c’est parti",
                   text: "15\u{00A0}jours d’essai, sans mot de passe ni carte bancaire. Votre voix part chez ElevenLabs pour être transcrite\u{00A0}; le texte passe par notre serveur, qui ne le garde pas, pour être mis en forme par Claude, chez Anthropic.")
        AccountSection(model: model.account).frame(maxWidth: 640)
    }

    @ViewBuilder
    private var ownKeys: some View {
        StepHeader(step: .signIn, title: "Vos clés API",
                   text: "Souffle utilise vos propres comptes\u{00A0}: l’audio part chez ElevenLabs, le texte chez Anthropic. Les clés restent dans le Trousseau de ce Mac.")
        OwnKeysForm(keys: model.keys).frame(maxWidth: 640)
    }
}
