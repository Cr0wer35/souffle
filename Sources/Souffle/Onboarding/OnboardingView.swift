import AppKit
import SwiftUI

/// Onboarding en 4 étapes, d'après les maquettes : micro, Accessibilité, clés, essai.
struct OnboardingView: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 48)
                .padding(.vertical, 44)
        }
        .frame(width: 900, height: 600)
        .background(Theme.surface)
        .onAppear { model.startPolling() }
        .onDisappear { model.stopPolling() }
    }

    // MARK: - Barre latérale

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 10) {
                Image(nsImage: LogoImage.appIcon(size: 64))
                    .resizable()
                    .frame(width: 34, height: 34)
                Text("souffle")
                    .font(.system(size: 20, weight: .bold))
                    .tracking(-0.8)
            }
            .padding(.top, 36)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(OnboardingModel.Step.allCases, id: \.self) { step in
                    stepRow(step)
                }
            }

            Spacer()
            Text("Souffle ne demande que le micro et l’Accessibilité. Rien d’autre.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 24)
        .frame(width: 240)
        .frame(maxHeight: .infinity)
        .background(Color.white)
    }

    private func stepRow(_ step: OnboardingModel.Step) -> some View {
        let isCurrent = model.step == step
        let isDone = model.isDone(step)
        return Button {
            model.step = step
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(isDone ? Theme.lime600 : (isCurrent ? Theme.ink : Theme.border))
                    if isDone {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                    } else {
                        Text("\(step.rawValue + 1)").font(.system(size: 12, weight: .bold))
                    }
                }
                .foregroundStyle(isDone || isCurrent ? Color.white : Theme.secondaryText)
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 2) {
                    Text(step.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(step.subtitle).font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(isCurrent ? Theme.surface : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Contenu

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .microphone: microphoneStep
        case .accessibility: accessibilityStep
        case .keys: keysStep
        case .tryIt: tryStep
        }
    }

    private func header(_ step: OnboardingModel.Step, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Étape \(step.rawValue + 1) sur \(OnboardingModel.Step.allCases.count)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.lime700)
            Text(title).font(.system(size: 30, weight: .bold)).tracking(-0.6)
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 520, alignment: .leading)
        }
    }

    private var microphoneStep: some View {
        VStack(alignment: .leading, spacing: 28) {
            header(.microphone, title: "Laissez Souffle vous entendre",
                   text: "Le micro ne s’ouvre que pendant que vous maintenez fn. La pastille l’indique toujours.")
            card {
                statusIcon("mic.fill", done: model.microphoneGranted)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Micro").font(.system(size: 15, weight: .semibold))
                    Text(model.microphoneGranted ? "Autorisé" : "macOS va afficher sa demande d’autorisation.")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if model.microphoneGranted {
                    primaryButton("Continuer", action: model.next)
                } else {
                    primaryButton("Autoriser le micro", action: model.requestMicrophone)
                }
            }
        }
    }

    private var accessibilityStep: some View {
        VStack(alignment: .leading, spacing: 28) {
            header(.accessibility, title: "Écrire dans toutes vos apps",
                   text: "L’Accessibilité permet de lire le texte autour du curseur et d’y coller le résultat. Autorisez-la, puis activez Souffle dans la liste. S’il n’y apparaît pas, glissez l’icône ci-dessous dedans.")
            HStack(spacing: 20) {
                draggableAppIcon
                VStack(alignment: .leading, spacing: 6) {
                    Text("Glissez-moi dans la liste Accessibilité").font(.system(size: 14, weight: .semibold))
                    Text("On vérifie chaque seconde : pas besoin de relancer Souffle.")
                        .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                }
            }
            HStack(spacing: 12) {
                if model.accessibilityGranted {
                    Label("Accessibilité accordée", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.lime700)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    primaryButton("Continuer", action: model.next)
                } else {
                    primaryButton("Autoriser l’Accessibilité") { Permissions.requestAccessibility() }
                }
            }
        }
    }

    private var draggableAppIcon: some View {
        HStack(spacing: 12) {
            Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 36, height: 36)
            Text("Souffle.app").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
        .onDrag { NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider() }
        .help("Glissez dans Réglages Système › Confidentialité et sécurité › Accessibilité")
    }

    private var keysStep: some View {
        VStack(alignment: .leading, spacing: 28) {
            header(.keys, title: "Vos clés API",
                   text: "Souffle utilise vos propres comptes. L’audio part chez ElevenLabs pour la transcription, le texte et 500 caractères de contexte chez Anthropic pour la mise en forme. Les clés restent dans le Trousseau.")
            VStack(alignment: .leading, spacing: 14) {
                keyField("Clé ElevenLabs", text: $model.transcriptionKey)
                keyField("Clé Anthropic", text: $model.anthropicKey)
            }
            .frame(maxWidth: 520)
            primaryButton("Enregistrer et continuer", action: model.next)
                .disabled(!model.keysComplete)
                .opacity(model.keysComplete ? 1 : 0.5)
        }
    }

    private var tryStep: some View {
        VStack(alignment: .leading, spacing: 24) {
            header(.tryIt, title: "Essayez : maintenez fn et parlez",
                   text: "Relâchez quand vous avez fini. Pour une dictée longue, fn + espace verrouille l’écoute.")
            VStack(alignment: .leading, spacing: 8) {
                Text("Zone d’essai").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.secondaryText)
                TextEditor(text: $model.tryText)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(height: 120)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
            }
            .frame(maxWidth: 560)
            if let warning = model.globeWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: 0x8A4B00))
                    .frame(maxWidth: 560, alignment: .leading)
            }
            primaryButton("Terminer", lime: true, action: model.finish)
        }
    }

    // MARK: - Briques

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 18) { content() }
            .padding(22)
            .frame(maxWidth: 600)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.border))
    }

    private func statusIcon(_ symbol: String, done: Bool) -> some View {
        Image(systemName: done ? "checkmark" : symbol)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(done ? Theme.lime950 : Theme.lime700)
            .frame(width: 52, height: 52)
            .background(RoundedRectangle(cornerRadius: 14).fill(done ? Theme.lime400 : Theme.lime100))
    }

    private func keyField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13, weight: .semibold))
            SecureField("Collez la clé", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
        }
    }

    private func primaryButton(_ title: String, lime: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(lime ? Theme.lime950 : Color.white)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(lime ? Theme.lime400 : Theme.ink))
        }
        .buttonStyle(.plain)
    }
}
