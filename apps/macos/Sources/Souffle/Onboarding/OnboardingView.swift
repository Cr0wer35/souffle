import AppKit
import SwiftUI

/// Onboarding en 6 étapes, d'après la maquette « Onboarding et permissions ».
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
                        .id(model.retirement.isAsked ? nil : model.step)
                        // Une étape remplace l'autre en fondu, avec une légère montée : un seul mouvement, calme.
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 8)),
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
        .animation(.spring(duration: 0.4, bounce: 0), value: model.step)
        .animation(.spring(duration: 0.4, bounce: 0), value: model.retirement.isAsked)
        .onAppear { model.startPolling() }
        .onDisappear { model.stopPolling() }
    }

    @ViewBuilder
    private var stepContent: some View {
        if model.retirement.isAsked {
            KeysRetired(retirement: model.retirement, accept: model.acceptRetiredKeys, later: model.onLater)
        } else {
            switch model.step {
            case .signIn: SignInStep(model: model)
            case .microphone: MicrophoneStep(model: model)
            case .accessibility: AccessibilityStep(model: model)
            case .dictationKey: KeyChoiceStep(model: model)
            case .tryIt: TryStep(model: model)
            case .done: DoneStep(model: model)
            }
        }
    }
}
