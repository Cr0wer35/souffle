import SouffleCore
import SwiftUI

/// Réglages › Compte : adresse, lien reçu par e-mail ou code, puis le compte connecté.
struct AccountSection: View {
    /// Acheté il y a moins de 14 jours : supprimer le compte ne rendrait rien, renoncer d'abord rend tout.
    struct Withdrawable {
        let cents: Int
        let open: () -> Void
    }

    @Bindable var model: AccountModel
    var withdrawable: Withdrawable?
    /// Un remboursement qui n'est pas encore parti : il ira au bout, mais plus aucun e-mail ne le dira.
    var isRefundPending = false

    var body: some View {
        RowGroup {
            switch model.phase {
            case .signedOut, .sendingLink:
                emailForm
            case .linkSent(let sent):
                codeForm(sentTo: sent.email)
            case .openingSession(let email?):
                codeForm(sentTo: email)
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
            if let withdrawable {
                Button("Renoncer d’abord, \(Euros.text(cents: withdrawable.cents)) remboursés", action: withdrawable.open)
            }
            Button("Supprimer mon compte", role: .destructive, action: model.deleteAccount)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(isRefundPending ? "Votre remboursement ira au bout, mais nous ne pourrons plus vous l’écrire.\n\n" : "")
                + Text(withdrawable.map { "Acheté il y a moins de 14\u{00A0}jours\u{00A0}: supprimer votre compte ne rembourse rien. Renoncez d’abord pour récupérer \(Euros.text(cents: $0.cents)).\n\n" } ?? "")
                + Text("Votre adresse et vos sessions sont effacées de nos serveurs, sans retour possible. Seules restent une empreinte de l’adresse, qui ne permet pas de la relire, et la date de fin de votre essai\u{00A0}: elles évitent d’en offrir un second. Un abonnement en cours est arrêté, et une offre à vie se retrouve en revenant avec la même adresse. Vos dictées restent sur ce Mac.")
        }
    }

    // MARK: - Connexion

    private var emailForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: "Votre compte Souffle",
                       detail: "Recevez un lien de connexion par e-mail\u{00A0}: pas de mot de passe à retenir.") { EmptyView() }
            EmailEntry(model: model, onCard: true).padding(.horizontal, 18).padding(.bottom, 16)
        }
    }

    private func codeForm(sentTo email: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: "Un lien vient de partir vers \(email)",
                       detail: "Ouvrez-le sur ce Mac, ou saisissez le code à 6\u{00A0}chiffres du même e-mail. Il est valable 15\u{00A0}minutes.") {
                EmptyView()
            }
            CodeEntry(model: model, onCard: true).padding(.horizontal, 18).padding(.bottom, 16)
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
                       detail: "Votre adresse et vos sessions sont effacées de nos serveurs. Vos dictées, gardées sur ce Mac, ne sont pas touchées.") {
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

    private static func planText(_ account: Account) -> String? {
        let now = Date()
        let plan = AccountPlan(account, now: now)
        switch plan {
        case .trial:
            let end = account.trialEndsAt.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR")))
            return plan.trialTitle.map { "\($0), jusqu’au \(end)." }
        case .free(let week):
            return week.detail(now: now)
        case .subscriber, .lifetime, .other:
            return nil
        }
    }
}
