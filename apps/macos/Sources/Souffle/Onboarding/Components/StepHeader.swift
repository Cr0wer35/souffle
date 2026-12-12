import AppKit
import SwiftUI

struct StepHeader: View {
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
