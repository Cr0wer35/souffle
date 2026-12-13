import SwiftUI

/// Réglages › Avancé : utiliser ses propres clés ElevenLabs et Anthropic à la place du compte Souffle.
struct AdvancedSettingsSection: View {
    /// Où défiler quand un autre écran y renvoie (`HomeModel.openOwnKeys`).
    static let anchor = "own-keys"

    @Bindable var keys: APIKeysForm

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Avancé").font(AppFont.font(15, .semibold))
            SettingGroup {
                SettingRow(title: "Utiliser mes propres clés",
                           detail: keys.areInUse
                               ? "Vos clés sont utilisées\u{00A0}: Souffle parle directement à ElevenLabs et Anthropic, qui vous facturent. Rien de ce que vous dictez ne passe par nos serveurs."
                               : "Avec un compte ElevenLabs et un compte Anthropic, qui vous facturent directement. Sans elles, Souffle utilise votre compte Souffle.") {
                    if keys.areInUse {
                        Button("Retirer mes clés…") { keys.confirmsRemoval = true }
                    }
                }
            }
            KeyRow(title: "ElevenLabs", subtitle: "Transcription", placeholder: "sk_…",
                   text: $keys.transcriptionKey, valid: keys.transcriptionKeyValid) {
                keys.openCreationPage(for: .transcription)
            }
            KeyRow(title: "Anthropic", subtitle: "Mise en forme", placeholder: "sk-ant-…",
                   text: $keys.anthropicKey, valid: keys.anthropicKeyValid) {
                keys.openCreationPage(for: .anthropic)
            }
            actions
        }
        .id(Self.anchor)
        .confirmationDialog("Retirer vos clés de ce Mac\u{00A0}?", isPresented: $keys.confirmsRemoval) {
            Button("Retirer mes clés", role: .destructive, action: keys.remove)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Souffle utilisera votre compte Souffle. Vos clés restent valables chez ElevenLabs et Anthropic.")
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button(action: keys.pasteFromClipboard) {
                Label("Coller une clé", systemImage: "doc.on.clipboard")
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("Enregistrer") { keys.save() }
                .buttonStyle(PrimaryButtonStyle(accent: true))
                .disabled(!keys.isComplete)
                .opacity(keys.isComplete ? 1 : 0.45)
            if let feedback = keys.feedback {
                Text(feedback).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            }
        }
    }
}
