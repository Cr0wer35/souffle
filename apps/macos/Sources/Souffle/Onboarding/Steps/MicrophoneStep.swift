import AppKit
import SwiftUI

struct MicrophoneStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            StepHeader(title: "Laissez Souffle vous entendre",
                       text: "Pour vos dictées, le micro ne s’ouvre que pendant que vous maintenez \(model.dictationKey.label).")
            PermissionCard(
                icon: .microphone, title: "Micro",
                detail: model.microphoneGranted ? "Autorisé" : "macOS va afficher sa demande d’autorisation.",
                granted: model.microphoneGranted
            ) {
                if model.microphoneGranted {
                    Button("Continuer") { model.next(from: .microphone) }.buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("Autoriser le micro", action: model.requestMicrophone).buttonStyle(PrimaryButtonStyle())
                }
            }
            .frame(maxWidth: 640)
        }
    }
}
