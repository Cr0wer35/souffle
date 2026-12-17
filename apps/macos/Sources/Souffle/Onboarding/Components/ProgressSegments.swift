import AppKit
import SwiftUI

struct ProgressSegments: View {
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
        .accessibilityElement()
        .accessibilityLabel("Étape \(current.rawValue + 1) sur \(OnboardingModel.Step.allCases.count)")
    }
}
