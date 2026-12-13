import AppKit
import SouffleCore
import SwiftUI

/// Réglages : compte, langue, modèle, raccourci, réunions, permissions, propres clés.
struct SettingsPane: View {
    let model: HomeModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                SettingsContent(model: model)
            }
            .scrollIndicators(.never)
            .task(id: model.showsOwnKeys) {
                guard model.showsOwnKeys else { return }
                // Le temps que la page soit posée : elle vient souvent d'être ouverte par ce même clic.
                try? await Task.sleep(for: .milliseconds(50))
                withAnimation(Motion.reveal) { proxy.scrollTo(AdvancedSettingsSection.anchor, anchor: .top) }
                model.showsOwnKeys = false
            }
        }
        // Les enregistrements ont pu changer ce qu'on sait du son du Mac.
        .onAppear { model.systemAudioAccess = Preferences.systemAudioAccess }
    }
}

/// Contenu des Réglages, séparé de son défilement pour pouvoir être rendu en image (ScreenRenderer).
struct SettingsContent: View {
    @Bindable var model: HomeModel

    var body: some View {
            VStack(alignment: .leading, spacing: 28) {
                Text("Réglages").headline(30)
                if model.offersAccount {
                    section("Compte") {
                        AccountSection(model: model.account)
                    }
                }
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
                            SettingWarning.globeKey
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
                        SettingRow(title: "Couper le son pendant la dictée",
                                   detail: "La musique et les vidéos se taisent quand vous parlez, puis reprennent.") {
                            Toggle("Couper le son pendant la dictée", isOn: $model.mutesWhileDictating)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(Theme.lime600)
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
                MeetingsSettingsSection(model: model)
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
                AdvancedSettingsSection(keys: model.keys, offersAccount: model.offersAccount)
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

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(AppFont.font(15, .semibold))
            content()
        }
    }
}
