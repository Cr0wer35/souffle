import AppKit
import SwiftUI

struct TryStep: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            let key = model.dictationKey.label
            StepHeader(step: .tryIt, title: "Maintenez \(key) et parlez",
                       text: "Relâchez quand vous avez fini\u{00A0}: le texte arrive là où se trouve le curseur. Pour une dictée longue, appuyez deux fois sur \(key), puis une fois pour terminer.")
            HStack(spacing: 20) {
                PressingKeycap(label: key)
                PillPreview()
            }
            TextEditor(text: $model.tryText)
                .font(AppFont.font(15))
                .scrollContentBackground(.hidden)
                .padding(14)
                .frame(maxWidth: 640, minHeight: 110, maxHeight: 110)
                .surfaceCard()
            Button("Continuer", action: model.next).buttonStyle(PrimaryButtonStyle(accent: true))
        }
    }
}
