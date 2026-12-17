import AppKit
import SwiftUI

/// Une première dictée, dans un champ qui a déjà le clavier : on parle, et le texte arrive sous les yeux.
struct TryStep: View {
    @Bindable var model: OnboardingModel

    private var hasWritten: Bool { !model.tryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            let key = model.dictationKey.label
            StepHeader(title: "Maintenez \(key) et parlez",
                       text: "Dites ce qui vous passe par la tête, puis relâchez : votre texte s’écrit juste en dessous.")
            HStack(spacing: 20) {
                PressingKeycap(label: key)
                PillPreview()
            }
            field
            HStack(spacing: 16) {
                Button("Continuer") { model.next(from: .tryIt) }.buttonStyle(PrimaryButtonStyle())
                if hasWritten {
                    HStack(spacing: 8) {
                        CheckBadge()
                        Text("C’est écrit. Ce sera pareil dans toutes vos apps.")
                            .font(AppFont.font(14, .semibold)).foregroundStyle(Theme.lime700)
                    }
                    .transition(.opacity)
                }
            }
            Text("Pour une dictée longue, appuyez deux fois sur \(key), puis une fois pour terminer.")
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        }
        .animation(.easeOut(duration: 0.25), value: hasWritten)
    }

    private var field: some View {
        TextEditor(text: $model.tryText)
            .font(AppFont.font(15))
            .scrollContentBackground(.hidden)
            .focusedWithItsWindow()
            .overlay(alignment: .topLeading) {
                if model.tryText.isEmpty {
                    Text("« Bonjour Claire, on se voit demain à 15 h ? »")
                        .font(AppFont.font(15)).foregroundStyle(Theme.secondaryText)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(14)
            .frame(maxWidth: 640, minHeight: 110, maxHeight: 110)
            .surfaceCard(highlighted: true)
    }
}
