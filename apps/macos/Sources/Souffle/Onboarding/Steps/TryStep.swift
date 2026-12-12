import AppKit
import SwiftUI

struct TryStep: View {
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
                .surfaceCard()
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
