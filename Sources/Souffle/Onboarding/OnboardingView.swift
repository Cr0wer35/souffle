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
