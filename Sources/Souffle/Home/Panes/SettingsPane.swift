import SouffleCore
import SwiftUI

/// Réglages : clés, langue, modèle, raccourci, permissions.
struct SettingsPane: View {
    let model: HomeModel

    var body: some View {
        ScrollView {
            SettingsContent(model: model)
        }
        .scrollIndicators(.never)
    }
}

/// Contenu des Réglages, séparé de son défilement pour pouvoir être rendu en image (ScreenRenderer).
struct SettingsContent: View {
    @Bindable var model: HomeModel

    var body: some View {
            VStack(alignment: .leading, spacing: 28) {
                Text("Réglages").headline(30)
                keysSection
                section("Dictée") {
                    Picker("Langue", selection: $model.languageCode) {
                        Text("Français").tag("fr")
                        Text("Anglais").tag("en")
                        Text("Détection automatique").tag("")
                    }
                    .frame(maxWidth: 360)
                    Picker("Mise en forme", selection: $model.formattingModel) {
                        ForEach(FormattingModel.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .frame(maxWidth: 360)
                    Text("fn maintenu : dictée. Deux appuis rapides : mains libres, un appui pour terminer.")
                        .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                }
                section("Permissions") {
                    HStack(spacing: 10) {
                        let granted = Permissions.isAccessibilityTrusted
                        Circle().fill(granted ? Theme.lime600 : .orange).frame(width: 8, height: 8)
                        Text(granted ? "Micro et Accessibilité : réglés" : "Accessibilité requise pour écrire dans vos apps")
                            .font(AppFont.font(14))
                        Spacer()
                        Button("Configuration guidée…", action: model.openOnboarding)
                    }
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
    }

    private var keysSection: some View {
        let keys = Bindable(model.keys)
        return section("Clés API") {
            KeyRow(title: "ElevenLabs", subtitle: "Transcription", placeholder: "sk_…",
                   text: keys.transcriptionKey, valid: model.keys.transcriptionKeyValid) {
                model.keys.openCreationPage(for: .transcription)
            }
            KeyRow(title: "Anthropic", subtitle: "Mise en forme", placeholder: "sk-ant-…",
                   text: keys.anthropicKey, valid: model.keys.anthropicKeyValid) {
                model.keys.openCreationPage(for: .anthropic)
            }
            HStack(spacing: 12) {
                Button {
                    model.keys.pasteFromClipboard()
                } label: {
                    Label("Coller une clé", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Enregistrer") {
                    if model.keys.save() { model.keys.feedback = "Clés enregistrées dans le Trousseau." }
                }
                .buttonStyle(PrimaryButtonStyle(accent: true))
                .disabled(!model.keys.isComplete)
                .opacity(model.keys.isComplete ? 1 : 0.45)
                if let feedback = model.keys.feedback {
                    Text(feedback).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(AppFont.font(15, .semibold))
            content()
        }
    }
}
