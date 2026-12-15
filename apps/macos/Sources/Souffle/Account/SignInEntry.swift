import SwiftUI

/// L'adresse et « Recevoir le lien » : la même à la première ouverture et dans Réglages › Compte.
struct EmailEntry: View {
    @Bindable var model: AccountModel
    /// Posé dans une carte blanche, le champ est gris ; sinon il est blanc.
    var onCard = false

    var body: some View {
        let sending = model.phase != .signedOut
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                // `verbatim` : sinon SwiftUI en fait un lien bleu souligné.
                TextField(text: $model.email, prompt: Text.fieldExample("vous@exemple.fr")) { Text("Adresse e-mail") }
                    .onSubmit(model.sendLink)
                    .disabled(sending)
                    .modifier(AccountField(onCard: onCard))
                Button(sending ? "Envoi…" : "Recevoir le lien", action: model.sendLink)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canSendLink)
            }
            TermsLine()
        }
    }
}

/// Ce qu'on accepte en créant un compte, à lire avant.
private struct TermsLine: View {
    var body: some View {
        // Un seul texte : il passe à la ligne comme une phrase quand la place manque. On n'accepte pas une notice, on la lit.
        Text(Self.sentence).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText).tint(Theme.lime700)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static var sentence: AttributedString {
        var text = AttributedString("En créant un compte, vous acceptez les ")
        text += link("conditions", SouffleSite.terms)
        text += AttributedString(". Vos données\u{00A0}: ")
        text += link("confidentialité", SouffleSite.privacy)
        text += AttributedString(".")
        return text
    }

    private static func link(_ words: String, _ url: URL) -> AttributedString {
        var link = AttributedString(words)
        link.link = url
        link.foregroundColor = Theme.lime700
        return link
    }
}

/// Le code à six chiffres reçu avec le lien, et de quoi recommencer.
struct CodeEntry: View {
    @Bindable var model: AccountModel
    var onCard = false

    var body: some View {
        let checking = if case .openingSession = model.phase { true } else { false }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField(text: $model.code, prompt: Text.fieldExample("123456")) { Text("Code à six chiffres") }
                    .textContentType(.oneTimeCode)
                    .onSubmit(model.submitCode)
                    .disabled(checking)
                    .modifier(AccountField(onCard: onCard, monospaced: true))
                    .frame(width: 160)
                Button(checking ? "Vérification…" : "Valider", action: model.submitCode)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canSubmitCode)
            }
            HStack(spacing: 18) {
                Button("Recevoir un nouveau lien", action: model.resendLink)
                Button("Changer d’adresse", action: model.changeEmail)
            }
            .buttonStyle(.plain)
            .font(AppFont.font(13, .medium)).foregroundStyle(Theme.lime700)
            .disabled(checking)
        }
    }
}

/// Champ de saisie du compte, de la même forme que celui des clés.
private struct AccountField: ViewModifier {
    let onCard: Bool
    var monospaced = false

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(monospaced ? .system(size: 16, weight: .medium, design: .monospaced) : AppFont.font(14))
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(onCard ? Theme.surface : Color.white))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(onCard ? Color.clear : Theme.border))
    }
}
