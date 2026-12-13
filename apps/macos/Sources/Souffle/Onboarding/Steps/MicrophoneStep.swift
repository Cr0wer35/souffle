import AppKit
import SwiftUI

struct MicrophoneStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            StepHeader(step: .microphone, title: "Laissez Souffle vous entendre",
                       text: "Le micro ne s’ouvre que pendant que vous maintenez \(model.dictationKey.label). La pastille l’indique toujours.")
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
            .frame(maxWidth: 640)
        }
    }
}
