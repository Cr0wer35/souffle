import SouffleCore
import SwiftUI

/// Réglages › Compte : adresse, lien reçu par e-mail ou code, puis le compte connecté.
struct AccountSection: View {
    @Bindable var model: AccountModel

    var body: some View {
        RowGroup {
            switch model.phase {
            case .signedOut, .sendingLink:
                emailForm
            case .linkSent(let email):
                codeForm(sentTo: email, checking: false)
            case .openingSession(let email?):
                codeForm(sentTo: email, checking: true)
            case .openingSession(nil), .restoring:
                SettingRow(title: "Connexion à votre compte…") { EmptyView() }
            case .unreachable:
                unreachable
            case .signedIn(let account):
                signedIn(account, leaving: false)
            case .leaving(let account):
                signedIn(account, leaving: true)
            }
            if let error = model.error {
                SettingWarning(message: error)
            }
        }
        .confirmationDialog("Supprimer votre compte\u{00A0}?", isPresented: $model.confirmsDeletion) {
            Button("Supprimer mon compte", role: .destructive, action: model.deleteAccount)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Votre adresse, votre essai et vos sessions sont effacés de nos serveurs, sans retour possible. Vos dictées restent sur ce Mac.")
        }
    }

    // MARK: - Connexion

    private var emailForm: some View {
        let sending = model.phase != .signedOut
        return VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: "Votre compte Souffle",
                       detail: "Recevez un lien de connexion par e-mail\u{00A0}: pas de mot de passe à retenir.") { EmptyView() }
            HStack(spacing: 12) {
                // `verbatim` : sinon SwiftUI en fait un lien bleu souligné.
                TextField(text: $model.email, prompt: Text(verbatim: "vous@exemple.fr")) { Text("Adresse e-mail") }
                    .onSubmit(model.sendLink)
                    .disabled(sending)
                    .modifier(AccountField())
                Button(sending ? "Envoi…" : "Recevoir le lien", action: model.sendLink)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canSendLink)
            }
            .padding(.horizontal, 18).padding(.bottom, 16)
        }
    }

    private func codeForm(sentTo email: String, checking: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: "Un lien vient de partir vers \(email)",
                       detail: "Ouvrez-le sur ce Mac, ou saisissez le code à 6\u{00A0}chiffres du même e-mail. Il est valable 15\u{00A0}minutes.") {
                EmptyView()
            }
            HStack(spacing: 12) {
                TextField("123456", text: $model.code)
                    .textContentType(.oneTimeCode)
                    .onSubmit(model.submitCode)
                    .disabled(checking)
                    .modifier(AccountField(monospaced: true))
                    .frame(width: 160)
                Button(checking ? "Vérification…" : "Valider", action: model.submitCode)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canSubmitCode)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            HStack(spacing: 18) {
                Button("Recevoir un nouveau lien", action: model.resendLink)
                Button("Changer d’adresse", action: model.changeEmail)
            }
            .buttonStyle(.link)
            .font(AppFont.font(13, .medium))
            .disabled(checking)
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 16)
        }
    }

    // MARK: - Connecté

    private func signedIn(_ account: Account, leaving: Bool) -> some View {
        VStack(spacing: 0) {
            SettingRow(title: account.email, detail: Self.planText(account)) {
                Button(leaving ? "Déconnexion…" : "Se déconnecter", action: model.signOut)
                    .buttonStyle(SecondaryButtonStyle(size: .row))
                    .disabled(leaving)
            }
            RowDivider()
            SettingRow(title: "Supprimer mon compte",
                       detail: "Votre compte est effacé de nos serveurs. Vos dictées, gardées sur ce Mac, ne sont pas touchées.") {
                Button("Supprimer…") { model.confirmsDeletion = true }
                    .buttonStyle(SecondaryButtonStyle(size: .row, destructive: true))
                    .disabled(leaving)
            }
        }
    }

    private var unreachable: some View {
        SettingRow(title: "Compte Souffle", detail: "Votre session est ouverte, mais votre compte n’a pas pu être lu.") {
            HStack(spacing: 8) {
                Button("Réessayer", action: model.retry)
                Button("Se déconnecter", action: model.signOut)
            }
            .buttonStyle(SecondaryButtonStyle(size: .row))
        }
    }

    /// Seul l'essai a quelque chose à dire ; les autres offres arrivent avec l'abonnement.
    private static func planText(_ account: Account) -> String? {
        let trial = Trial(account, now: Date())
        switch trial {
        case .running:
            let end = account.trialEndsAt.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR")))
            return trial.title.map { "\($0), jusqu’au \(end)." }
        case .over:
            return "Essai terminé. Vous pouvez continuer avec vos propres clés, dans l’onglet Avancé."
        case .notInTrial:
            return nil
        }
    }
}

/// Champ de saisie des Réglages, de la même forme que celui des clés.
private struct AccountField: ViewModifier {
    var monospaced = false

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(monospaced ? .system(size: 16, weight: .medium, design: .monospaced) : AppFont.font(14))
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface))
    }
}
