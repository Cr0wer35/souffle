import AppKit
import SwiftUI

/// Onboarding en 4 étapes, d'après la maquette « Onboarding et permissions ».
/// Pas de @State : la macro SwiftUI n'existe pas sans Xcode. L'état vit dans OnboardingModel,
/// les animations en boucle passent par PhaseAnimator et TimelineView.
struct OnboardingView: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        HStack(spacing: 0) {
            OnboardingSidebar(model: model)
            ZStack(alignment: .topLeading) {
                DecorativeArcs()
                VStack(alignment: .leading, spacing: 32) {
                    ProgressSegments(current: model.step, isDone: model.isDone)
                    stepContent
                        .id(model.step)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .opacity
                        ))
                }
                .padding(.horizontal, 56)
                .padding(.top, 52)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .clipped()
        }
        .frame(width: 960, height: 620)
        .background(Theme.surface)
        .animation(.spring(duration: 0.45, bounce: 0.15), value: model.step)
        .onAppear { model.startPolling() }
        .onDisappear { model.stopPolling() }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch model.step {
        case .microphone: MicrophoneStep(model: model)
        case .accessibility: AccessibilityStep(model: model)
        case .keys: KeysStep(model: model)
        case .tryIt: TryStep(model: model)
        }
    }
}

// MARK: - Étapes

private struct MicrophoneStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            StepHeader(step: .microphone, title: "Laissez Souffle vous entendre",
                       text: "Le micro ne s’ouvre que pendant que vous maintenez fn. La pastille l’indique toujours.")
            PermissionCard(
                symbol: "mic.fill", title: "Micro",
                detail: model.microphoneGranted ? "Autorisé" : "macOS va afficher sa demande d’autorisation.",
                granted: model.microphoneGranted
            ) {
                if model.microphoneGranted {
                    Button("Continuer", action: model.next).buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("Autoriser le micro", action: model.requestMicrophone).buttonStyle(PrimaryButtonStyle())
                }
            }
        }
    }
}

private struct AccessibilityStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            StepHeader(step: .accessibility, title: "Écrire dans toutes vos apps",
                       text: "Pour lire le texte autour du curseur et y coller le résultat. Un clic, puis activez Souffle dans la liste.")
            HStack(alignment: .top, spacing: 28) {
                SettingsIllustration(granted: model.accessibilityGranted)
                    .animation(.spring(duration: 0.4), value: model.showAccessibilityRepair)
                VStack(alignment: .leading, spacing: 16) {
                    if model.accessibilityGranted {
                        Label("Accessibilité accordée", systemImage: "checkmark.circle.fill")
                            .font(AppFont.font(15, .semibold))
                            .foregroundStyle(Theme.lime700)
                            .symbolEffect(.bounce, value: model.accessibilityGranted)
                    } else {
                        Button("Autoriser l’Accessibilité", action: model.requestAccessibility)
                            .buttonStyle(PrimaryButtonStyle())
                        if model.showAccessibilityRepair {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Souffle est activé mais macOS ne l’applique pas encore ?")
                                    .font(AppFont.font(13, .semibold))
                                Button("Réparer l’autorisation", action: model.repairAccessibility)
                                    .buttonStyle(PrimaryButtonStyle(accent: true))
                            }
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Text("Souffle n’apparaît pas dans la liste ? Glissez-le dedans :")
                            .font(AppFont.font(13))
                            .foregroundStyle(Theme.secondaryText)
                        DraggableAppChip()
                    }
                }
            }
        }
    }
}

private struct KeysStep: View {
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

private struct TryStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            StepHeader(step: .tryIt, title: "Maintenez fn et parlez",
                       text: "Relâchez quand vous avez fini : le texte arrive là où se trouve le curseur. Pour une dictée longue, appuyez deux fois sur fn, puis une fois pour terminer.")
            HStack(spacing: 20) {
                PressingKeycap()
                PillPreview()
            }
            TextEditor(text: $model.tryText)
                .font(AppFont.font(15))
                .scrollContentBackground(.hidden)
                .padding(14)
                .frame(maxWidth: 640, minHeight: 110, maxHeight: 110)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border))
            if let warning = model.globeWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(AppFont.font(13))
                    .foregroundStyle(Color(hex: 0x8A4B00))
                    .frame(maxWidth: 640, alignment: .leading)
            }
            Button("Terminer", action: model.finish).buttonStyle(PrimaryButtonStyle(accent: true))
        }
    }
}

// MARK: - Barre latérale et progression

private struct OnboardingSidebar: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 10) {
                Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 34, height: 34)
                Text("souffle").headline(21)
            }
            .padding(.top, 40)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(OnboardingModel.Step.allCases, id: \.self) { step in
                    StepRow(step: step, isCurrent: model.step == step, isDone: model.isDone(step)) {
                        model.step = step
                    }
                }
            }
            Spacer()
            Text("Souffle ne demande que le micro et l’Accessibilité. Rien d’autre.")
                .font(AppFont.font(12))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 24)
        .frame(width: 250)
        .frame(maxHeight: .infinity)
        .background(Color.white)
    }
}

private struct StepRow: View {
    let step: OnboardingModel.Step
    let isCurrent: Bool
    let isDone: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(isDone ? Theme.lime400 : (isCurrent ? Theme.ink : Theme.border))
                    if isDone {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.lime950)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Text("\(step.rawValue + 1)").font(AppFont.font(12, .bold))
                            .foregroundStyle(isCurrent ? Color.white : Theme.secondaryText)
                    }
                }
                .frame(width: 26, height: 26)
                .animation(.spring(duration: 0.4, bounce: 0.4), value: isDone)

                VStack(alignment: .leading, spacing: 2) {
                    Text(step.title).font(AppFont.font(14, .semibold)).foregroundStyle(Theme.ink)
                    Text(step.subtitle).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(isCurrent ? Theme.surface : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ProgressSegments: View {
    let current: OnboardingModel.Step
    let isDone: (OnboardingModel.Step) -> Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingModel.Step.allCases, id: \.self) { step in
                Capsule()
                    .fill(isDone(step) ? Theme.lime600 : (step == current ? Theme.ink : Theme.border))
                    .frame(width: step == current ? 44 : 22, height: 5)
            }
        }
        .animation(.spring(duration: 0.4), value: current)
    }
}

private struct StepHeader: View {
    let step: OnboardingModel.Step
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Étape \(step.rawValue + 1) sur \(OnboardingModel.Step.allCases.count)")
                .font(AppFont.font(13, .semibold))
                .foregroundStyle(Theme.lime700)
            Text(title).headline(34).foregroundStyle(Theme.ink)
            Text(text)
                .font(AppFont.font(15))
                .lineSpacing(3)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
        }
    }
}

// MARK: - Briques

private struct PermissionCard<Action: View>: View {
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: 18) {
            Image(systemName: granted ? "checkmark" : symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(granted ? Theme.lime950 : Theme.lime700)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: granted)
                .frame(width: 54, height: 54)
                .background(RoundedRectangle(cornerRadius: 15).fill(granted ? Theme.lime400 : Theme.lime100))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(AppFont.font(16, .semibold))
                Text(detail).font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            action()
        }
        .padding(22)
        .frame(maxWidth: 640)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(granted ? Theme.lime400 : Theme.border, lineWidth: granted ? 1.5 : 1))
        .animation(.spring(duration: 0.4), value: granted)
    }
}

private struct KeyRow: View {
    let title: String
    let subtitle: String
    let placeholder: String
    @Binding var text: String
    let valid: Bool
    let create: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppFont.font(14, .semibold))
                Text(subtitle).font(AppFont.font(12)).foregroundStyle(Theme.secondaryText)
            }
            .frame(width: 110, alignment: .leading)

            SecureField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(AppFont.font(14))
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.surface))

            if valid {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.lime600)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button("Créer ma clé", action: create)
                    .buttonStyle(.link)
                    .font(AppFont.font(13, .medium))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(valid ? Theme.lime400 : Theme.border))
        .animation(.spring(duration: 0.35, bounce: 0.4), value: valid)
    }
}

/// Mini fenêtre « Réglages Système › Accessibilité » : l'interrupteur de Souffle s'allume en boucle
/// tant que l'autorisation n'est pas donnée, pour montrer le geste attendu.
private struct SettingsIllustration: View {
    let granted: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach([0xFF5F57, 0xFEBC2E, 0x28C840], id: \.self) { Circle().fill(Color(hex: UInt32($0))).frame(width: 9, height: 9) }
                Text("Accessibilité").font(AppFont.font(12, .semibold)).padding(.leading, 8)
            }
            .padding(12)
            Divider()
            VStack(spacing: 8) {
                settingsRow(name: "Terminal", icon: Color(hex: 0x2B2B2B), on: false)
                if granted {
                    souffleRow(on: true)
                } else {
                    PhaseAnimator([false, true]) { on in
                        souffleRow(on: on)
                    } animation: { on in
                        on ? .spring(duration: 0.35).delay(0.8) : .easeInOut(duration: 0.3).delay(1.4)
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 300)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border))
        .shadow(color: .black.opacity(0.08), radius: 18, y: 10)
    }

    private func souffleRow(on: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: LogoImage.appIcon(size: 40)).resizable().frame(width: 22, height: 22)
            Text("Souffle").font(AppFont.font(13, .semibold))
            Spacer()
            Toggle("", isOn: .constant(on)).toggleStyle(.switch).tint(Color(hex: 0x34C759)).labelsHidden().allowsHitTesting(false)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.lime50 : Theme.surface))
    }

    private func settingsRow(name: String, icon: Color, on: Bool) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 5).fill(icon).frame(width: 22, height: 22)
            Text(name).font(AppFont.font(13))
            Spacer()
            Toggle("", isOn: .constant(on)).toggleStyle(.switch).labelsHidden().allowsHitTesting(false)
        }
        .padding(8)
    }
}

private struct DraggableAppChip: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: LogoImage.appIcon(size: 64)).resizable().frame(width: 28, height: 28)
            Text("Souffle.app").font(AppFont.font(13, .semibold)).foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ink))
        .onDrag { NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider() }
        .help("Glissez dans Réglages Système › Confidentialité et sécurité › Accessibilité")
    }
}

/// Touche fn qui s'enfonce en boucle.
private struct PressingKeycap: View {
    var body: some View {
        PhaseAnimator([false, true]) { pressed in
            Text("fn")
                .font(AppFont.font(18, .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 64, height: 56)
                .background(RoundedRectangle(cornerRadius: 12).fill(pressed ? Theme.lime200 : Color.white))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
                .shadow(color: .black.opacity(pressed ? 0.02 : 0.12), radius: pressed ? 1 : 0, y: pressed ? 1 : 4)
                .offset(y: pressed ? 3 : 0)
        } animation: { pressed in
            pressed ? .easeOut(duration: 0.15).delay(0.6) : .easeIn(duration: 0.15).delay(1.6)
        }
    }
}

/// Aperçu de la pastille en écoute : barres animées en continu.
private struct PillPreview: View {
    var body: some View {
        // 30 images par seconde suffisent pour ces barres ; le rythme de l'écran (jusqu'à 120) coûte pour rien.
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<14, id: \.self) { index in
                    let wave = (sin(time * 6 + Double(index) * 0.7) + 1) / 2
                    Capsule().fill(Theme.lime400).frame(width: 3, height: 5 + wave * 16)
                }
            }
            .frame(height: 22)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(Theme.ink))
        }
    }
}

/// Arcs fins des maquettes, en bas à droite.
private struct DecorativeArcs: View {
    var body: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width + 40, y: geometry.size.height + 60)
            ZStack {
                Circle().fill(Theme.lime200.opacity(0.55)).frame(width: 300, height: 300).position(center)
                Circle().stroke(Theme.lime400.opacity(0.35), lineWidth: 1.5).frame(width: 440, height: 440).position(center)
                Circle().stroke(Theme.lime200, lineWidth: 1.5).frame(width: 600, height: 600).position(center)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Bouton principal : noir, ou citron pour l'action finale ; s'enfonce légèrement à l'appui.
struct PrimaryButtonStyle: ButtonStyle {
    var accent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.font(14, .semibold))
            .foregroundStyle(accent ? Theme.lime950 : Color.white)
            .padding(.horizontal, 20)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12).fill(accent ? Theme.lime400 : Theme.ink))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
