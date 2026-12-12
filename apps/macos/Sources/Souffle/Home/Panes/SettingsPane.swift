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
                    SettingGroup {
                        SettingRow(title: "Langue", detail: "La langue que vous parlez le plus souvent.") {
                            Picker("Langue", selection: $model.languageCode) {
                                Text("Français").tag("fr")
                                Text("Anglais").tag("en")
                                Text("Détection automatique").tag("")
                            }
                            .labelsHidden()
                            .frame(width: 200, alignment: .trailing)
                        }
                        SettingDivider()
                        SettingRow(title: "Garder la dictée dans le presse-papier",
                                   detail: "Après le collage, le texte reste prêt à être recollé ailleurs avec ⌘V.") {
                            Toggle("Garder la dictée dans le presse-papier", isOn: $model.keepsDictationInClipboard)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(Theme.lime600)
                        }
                        SettingDivider()
                        SettingRow(title: "Raccourcis",
                                   detail: "fn maintenu : dictée. Deux appuis rapides : mains libres, un appui pour terminer. Dites « nouvelle ligne » ou « nouveau paragraphe » pour aller à la ligne.\nfn + ctrl : commande. Sélectionnez un texte et dites « plus court », « en anglais »… ; sans sélection, « écris une relance polie à Claire ».") {
                            EmptyView()
                        }
                    }
                }
                section("Mise en forme") {
                    SettingGroup {
                        SettingRow(title: "Mettre en forme avec Claude",
                                   detail: model.formatsWithClaude
                                       ? "Ponctuation, hésitations retirées, ton adapté à l’app : direct dans Slack, soigné dans Mail, fidèle dans le terminal."
                                       : "Le texte est collé tel que transcrit, sans passer par Claude : plus rapide, moins soigné.") {
                            Toggle("Mettre en forme avec Claude", isOn: $model.formatsWithClaude)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(Theme.lime600)
                        }
                        SettingDivider()
                        SettingRow(title: "Modèle", detail: "Haiku répond en quelques centaines de millisecondes ; Opus soigne davantage les textes longs.") {
                            Picker("Modèle", selection: $model.formattingModel) {
                                ForEach(FormattingModel.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 200, alignment: .trailing)
                            .disabled(!model.formatsWithClaude)
                        }
                    }
                }
                section("Permissions") {
                    SettingGroup {
                        let granted = Permissions.isAccessibilityTrusted
                        SettingRow(title: granted ? "Micro et Accessibilité réglés" : "Accessibilité requise",
                                   detail: granted ? nil : "Souffle en a besoin pour écrire dans vos apps.") {
                            HStack(spacing: 12) {
                                Circle().fill(granted ? Theme.lime600 : .orange).frame(width: 8, height: 8)
                                if !granted {
                                    Button("Terminer la configuration…", action: model.openOnboarding)
                                }
                            }
                        }
                    }
                }
                about
            }
            .frame(maxWidth: 640, alignment: .leading)
    }

    /// Fin des Réglages : la version, et d'où vient Souffle.
    private var about: some View {
        HStack {
            Text("Souffle \(Self.version)").font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            Spacer()
            MadeInFranceBadge()
        }
        .padding(.top, 8)
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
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
