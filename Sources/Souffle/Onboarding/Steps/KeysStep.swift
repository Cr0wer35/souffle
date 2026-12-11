import AppKit
import SwiftUI

struct KeysStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(step: .keys, title: "Vos clés API",
                       text: "Souffle utilise vos propres comptes : l’audio part chez ElevenLabs, le texte chez Anthropic. Les clés restent dans le Trousseau de ce Mac.")
            HStack(spacing: 12) {
                Button {
                    model.pasteKeyFromClipboard()
                } label: {
                    Label("Coller une clé", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(PrimaryButtonStyle())
                if let feedback = model.pasteFeedback {
                    Text(feedback)
                        .font(AppFont.font(13))
                        .foregroundStyle(Theme.secondaryText)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.pasteFeedback)

            VStack(spacing: 12) {
                KeyRow(title: "ElevenLabs", subtitle: "Transcription", placeholder: "sk_…",
                       text: $model.transcriptionKey, valid: model.transcriptionKeyValid) {
                    model.openCreationPage(for: .transcription)
                }
                KeyRow(title: "Anthropic", subtitle: "Mise en forme", placeholder: "sk-ant-…",
                       text: $model.anthropicKey, valid: model.anthropicKeyValid) {
                    model.openCreationPage(for: .anthropic)
                }
            }
            .frame(maxWidth: 640)

            Button("Enregistrer et continuer", action: model.next)
                .buttonStyle(PrimaryButtonStyle(accent: model.keysComplete))
                .disabled(!model.keysComplete)
                .opacity(model.keysComplete ? 1 : 0.45)
        }
    }
}
