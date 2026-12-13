import AppKit
import SwiftUI

struct AccessibilityStep: View {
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
                        Button("Continuer", action: model.next).buttonStyle(PrimaryButtonStyle())
                    } else {
                        Button("Autoriser l’Accessibilité", action: model.requestAccessibility)
                            .buttonStyle(PrimaryButtonStyle())
                        if model.showAccessibilityRepair {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Souffle est activé mais macOS ne l’applique pas encore\u{00A0}?")
                                    .font(AppFont.font(13, .semibold))
                                Button("Réparer l’autorisation", action: model.repairAccessibility)
                                    .buttonStyle(PrimaryButtonStyle(accent: true))
                            }
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                        Text("Souffle n’apparaît pas dans la liste\u{00A0}? Glissez-le dedans\u{00A0}:")
                            .font(AppFont.font(13))
                            .foregroundStyle(Theme.secondaryText)
                        DraggableAppChip()
                    }
                }
            }
        }
    }
}
