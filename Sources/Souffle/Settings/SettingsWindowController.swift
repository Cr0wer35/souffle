import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(form: SettingsForm())))
            window.title = "Souffle"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

/// État du formulaire. Pas de @State : la macro SwiftUI n'existe pas sans Xcode, Observation si.
@MainActor
@Observable
private final class SettingsForm {
    var transcriptionKey = Credentials.get(.transcription) ?? ""
    var anthropicKey = Credentials.get(.anthropic) ?? ""
    var languageCode = Preferences.languageCode
    var model = Preferences.formattingModel
    var accessibilityGranted = Permissions.isAccessibilityTrusted
    var saved = false

    func save() {
        Credentials.set(transcriptionKey, for: .transcription)
        Credentials.set(anthropicKey, for: .anthropic)
        Preferences.languageCode = languageCode
        Preferences.formattingModel = model.trimmingCharacters(in: .whitespaces)
        saved = true
    }
}

private struct SettingsView: View {
    @Bindable var form: SettingsForm

    private let lime = Color(red: 0.39, green: 0.67, blue: 0.05)

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Réglages").font(.system(size: 24, weight: .bold))

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    SecureField("Clé ElevenLabs (transcription)", text: $form.transcriptionKey)
                    SecureField("Clé Anthropic (mise en forme)", text: $form.anthropicKey)
                    Text("Stockées dans le Trousseau. L’audio part chez ElevenLabs, le texte et 500 caractères de contexte chez Anthropic.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Langue", selection: $form.languageCode) {
                        Text("Français").tag("fr")
                        Text("Anglais").tag("en")
                        Text("Détection automatique").tag("")
                    }
                    TextField("Modèle de mise en forme", text: $form.model)
                }
                .padding(6)
            }

            HStack(spacing: 10) {
                Circle().fill(form.accessibilityGranted ? lime : .orange).frame(width: 8, height: 8)
                Text(form.accessibilityGranted ? "Accessibilité accordée" : "Accessibilité requise pour écrire dans vos apps")
                    .font(.callout)
                Spacer()
                if !form.accessibilityGranted {
                    Button("Ouvrir Réglages Système") { Permissions.openAccessibilitySettings() }
                }
            }

            HStack {
                if form.saved { Text("Enregistré").foregroundStyle(lime) }
                Spacer()
                Button("Enregistrer") { form.save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            form.accessibilityGranted = Permissions.isAccessibilityTrusted
        }
    }
}
