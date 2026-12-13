import SwiftUI

/// Les deux clés, « Coller une clé » et « Enregistrer » : Réglages › Avancé, et la configuration guidée quand il n'y a pas
/// encore de compte à ouvrir.
struct OwnKeysForm: View {
    @Bindable var keys: APIKeysForm

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            KeyRow(title: "ElevenLabs", subtitle: "Transcription", placeholder: "sk_…",
                   text: $keys.transcriptionKey, valid: keys.transcriptionKeyValid) {
                keys.openCreationPage(for: .transcription)
            }
            KeyRow(title: "Anthropic", subtitle: "Mise en forme", placeholder: "sk-ant-…",
                   text: $keys.anthropicKey, valid: keys.anthropicKeyValid) {
                keys.openCreationPage(for: .anthropic)
            }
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
}
