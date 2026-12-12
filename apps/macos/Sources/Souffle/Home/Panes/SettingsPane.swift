import AppKit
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
                        SettingRow(title: "Touche de dictée",
                                   detail: "Celle que vous maintenez pour parler, dans n’importe quelle app. Les touches ⌥ et ⌘ de gauche gardent leur rôle.") {
                            HStack(spacing: 8) {
                                ForEach(DictationKey.allCases, id: \.self) { key in
                                    KeyChoice(label: key.label, selected: model.dictationKey == key) { model.dictationKey = key }
                                }
                            }
                        }
                        if model.dictationKey == .fn, model.globeKeyHasAction {
                            SettingWarning(message: "fn ouvre aussi un panneau de macOS (emoji ou langue). Réglez « Appuyer sur la touche 🌐 » sur « Ne rien faire », ou choisissez ⌥ droite.",
                                           button: ("Ouvrir les réglages Clavier", MacKeyboardConflicts.openKeyboardSettings))
                        }
                        SettingDivider()
                        SettingRow(title: "Recherche partout",
                                   detail: "Ouvre la recherche depuis n’importe quelle app. Tant que Souffle tourne, les autres apps ne reçoivent plus ce raccourci.") {
                            HStack(spacing: 8) {
                                ForEach(SearchShortcut.allCases, id: \.self) { shortcut in
                                    KeyChoice(label: shortcut.label, selected: model.searchShortcut == shortcut) { model.searchShortcut = shortcut }
                                }
                            }
                        }
                        if model.searchShortcutRefused {
                            SettingWarning(message: "\(model.searchShortcut.label) est déjà pris par une autre app : la recherche ne s’ouvre pas avec. Choisissez-en un autre.")
                        }
                        SettingDivider()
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
                        let key = model.dictationKey.label
                        SettingRow(title: "Raccourcis",
                                   detail: "\(key) maintenu : dictée. Deux appuis rapides : mains libres, un appui pour terminer. Dites « nouvelle ligne » ou « nouveau paragraphe » pour aller à la ligne.\n\(key) + ctrl : commande. Sélectionnez un texte et dites « plus court », « en anglais »… ; sans sélection, « écris une relance polie à Claire ».") {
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
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                let current = MacKeyboardConflicts.globeKeyHasAction
                // N'affecter que si ça change : @Observable notifie même à valeur égale.
                if current != model.globeKeyHasAction { model.globeKeyHasAction = current }
            }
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

/// Une touche proposée comme touche de dictée, dessinée en touche de clavier ; la choisie est enfoncée.
private struct KeyChoice: View {
    let label: String
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Text(label)
                .font(AppFont.font(14, .semibold))
                .lineLimit(1).fixedSize()
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .frame(minWidth: 48)
                .frame(height: 40)
                // Ombre sur le fond seul : sur le texte, elle le dédoublerait.
                .background(
                    RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.lime200 : Color.white)
                        .shadow(color: .black.opacity(selected ? 0.02 : 0.12), radius: selected ? 1 : 0, y: selected ? 1 : 3)
                )
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Theme.lime600 : Theme.border))
                .offset(y: selected ? 2 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Un avertissement sous un réglage, en orange : ce que Souffle ne peut pas régler seul, et où le régler.
private struct SettingWarning: View {
    let message: String
    var button: (title: String, action: () -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: 0xC26A00))
            Text(message)
                .font(AppFont.font(13)).foregroundStyle(Color(hex: 0x8A4B00))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let button { Button(button.title, action: button.action) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFFF4E0)))
        .padding(.horizontal, 20).padding(.bottom, 14)
    }
}
