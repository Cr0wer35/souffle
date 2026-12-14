import SwiftUI

/// De quoi dicter, le plus simplement possible : une adresse, et c'est tout. Tant que Souffle n'a pas de serveur, ses
/// propres clés.
struct SignInStep: View {
    let model: OnboardingModel

    var body: some View {
        if model.offersAccount {
            account
        } else {
            VStack(alignment: .leading, spacing: 24) {
                StepHeader(title: "Vos clés API",
                           text: "L’audio part chez ElevenLabs, le texte chez Anthropic. Vos clés restent dans le Trousseau de ce Mac.")
                OwnKeysForm(keys: model.keys).frame(maxWidth: 640)
                if model.isDone(.signIn) { continueButton }
            }
        }
    }

    private var account: some View {
        VStack(alignment: .leading, spacing: 22) {
            AnimationView(animation: model.isDone(.signIn) ? .mascotHappy : .mascotIdle).frame(width: 96, height: 96)
                .padding(.leading, -14)
            switch model.account.phase {
            case .signedOut, .sendingLink:
                StepHeader(title: "Votre e-mail, et c’est parti", text: "15\u{00A0}jours d’essai, sans carte bancaire.")
                EmailEntry(model: model.account).frame(maxWidth: 440)
            case .linkSent(let sent):
                codeForm(sentTo: sent.email)
            case .openingSession(let email?):
                codeForm(sentTo: email)
            case .openingSession(nil), .restoring:
                StepHeader(title: "Connexion…", text: "Votre compte arrive.")
            case .unreachable:
                StepHeader(title: "Votre compte n’a pas répondu", text: "Vérifiez votre connexion, puis réessayez.")
                Button("Réessayer", action: model.account.retry).buttonStyle(SecondaryButtonStyle())
            case .signedIn(let account), .leaving(let account):
                StepHeader(title: "Votre compte est prêt", text: account.email)
            }
            if let error = model.account.error {
                Text(error).font(AppFont.font(13)).foregroundStyle(StatusColors.amberText)
            }
            if model.isDone(.signIn) {
                continueButton
            } else if case .signedOut = model.account.phase {
                Button("J’ai déjà mes clés", action: model.openOwnKeys)
                    .buttonStyle(.plain)
                    .font(AppFont.font(13, .medium)).foregroundStyle(Theme.secondaryText)
                    .help("Vos propres clés ElevenLabs et Anthropic")
            }
        }
    }

    @ViewBuilder
    private func codeForm(sentTo email: String) -> some View {
        StepHeader(title: "Regardez vos e-mails", text: "Ouvrez le lien envoyé à \(email), ou tapez son code.")
        CodeEntry(model: model.account)
    }

    private var continueButton: some View {
        Button("Continuer", action: model.next).buttonStyle(PrimaryButtonStyle())
    }
}
