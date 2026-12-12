import SwiftUI

/// Confidentialité : ce qui part en ligne, ce qui reste sur ce Mac, et l'historique.
struct PrivacyPane: View {
    @Bindable var model: HomeModel

    var body: some View {
        let history = Bindable(model.history)
        VStack(alignment: .leading, spacing: 24) {
            Text("Confidentialité").headline(30)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Ce qui part en ligne").font(AppFont.font(15, .semibold)).foregroundStyle(Theme.lime50)
                    Text("Vers ElevenLabs : l’audio, pendant que vous parlez, et les mots du dictionnaire. Vers Anthropic : le texte dicté, au plus 500 caractères autour du curseur, et en mode commande (\(model.dictationKey.label) + ctrl) le texte sélectionné. Avec vos propres clés.")
                        .font(AppFont.font(14)).foregroundStyle(Theme.lime200).lineSpacing(3)
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 22).fill(Theme.lime950))

                VStack(alignment: .leading, spacing: 10) {
                    Text("Ce qui reste sur ce Mac").font(AppFont.font(15, .semibold))
                    Text(model.history.keepsText
                         ? "Vos clés, dans le Trousseau. Dictionnaire et raccourcis. L’historique : date, app, nombre de mots, délai et texte de chaque dictée. Votre progression : mots, jours, apps et badges, sans aucun texte. Aucune télémétrie."
                         : "Vos clés, dans le Trousseau. Dictionnaire et raccourcis. L’historique : date, app, nombre de mots et délai de chaque dictée, sans le texte. Votre progression : mots, jours, apps et badges, sans aucun texte. Aucune télémétrie.")
                        .font(AppFont.font(14)).foregroundStyle(Theme.secondaryText).lineSpacing(3)
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .surfaceCard(cornerRadius: 22)
            }
            .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    Toggle("Garder l’historique des dictées", isOn: history.isEnabled)
                        .toggleStyle(.switch)
                        .tint(Theme.lime600)
                    Spacer()
                    Button("Effacer l’historique") { model.history.clear() }
                        .disabled(model.history.records.isEmpty)
                }
                Toggle("Garder aussi le texte, pour le retrouver et le recopier depuis l’Accueil", isOn: history.keepsText)
                    .toggleStyle(.switch)
                    .tint(Theme.lime600)
                    .disabled(!model.history.isEnabled)
                HStack(spacing: 16) {
                    Text("Effacer l’historique garde la progression et les badges.")
                        .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Button("Remettre la progression à zéro") { model.progress.reset() }
                        .disabled(model.progress.snapshot.dictations == 0)
                }
            }
            .padding(18)
            .surfaceCard()
            Text("Rien n’est jamais dicté dans un champ mot de passe : ni audio envoyé, ni texte collé.")
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: 720, alignment: .leading)
    }
}
