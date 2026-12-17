import AppKit
import SwiftUI

/// Onboarding en 7 étapes : installer, essayer, c'est prêt (canevas, « Bienvenue, pour tout faire découvrir »).
/// Pas de @State : la macro SwiftUI n'existe pas sans Xcode. L'état vit dans OnboardingModel,
/// les animations en boucle passent par PhaseAnimator et TimelineView.
struct OnboardingView: View {
    static let size = CGSize(width: 960, height: 660)

    @Bindable var model: OnboardingModel

    var body: some View {
        HStack(spacing: 0) {
            OnboardingSidebar(model: model)
            ZStack(alignment: .topLeading) {
                DecorativeArcs()
                OnboardingPage(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .clipped()
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Theme.surface)
        // La barre de titre est transparente et posée dessus : sans cela, elle descend tout, et le bas est coupé.
        .ignoresSafeArea()
        .animation(.spring(duration: 0.4, bounce: 0), value: model.step)
        .onAppear { model.startPolling() }
        .onDisappear { model.stopPolling() }
    }

}

/// Ce que montre une étape, à droite de la barre. Sa hauteur, marges comprises, tient dans la fenêtre : le rendu des écrans
/// s'arrête si l'une d'elles dépasse.
struct OnboardingPage: View {
    static let width = OnboardingView.size.width - OnboardingSidebar.width

    @Bindable var model: OnboardingModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            stepContent
                .id(model.step)
                // Une étape remplace l'autre en fondu, avec une légère montée : un seul mouvement, calme.
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 8)),
                    removal: .opacity
                ))
        }
        .padding(.horizontal, 56)
        .padding(.top, 60)
        .padding(.bottom, 32)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch model.step {
        case .signIn: SignInStep(model: model)
        case .microphone: MicrophoneStep(model: model)
        case .accessibility: AccessibilityStep(model: model)
        case .speak: SpeakStep(model: model)
        case .rewrite: RewriteStep(model: model)
        case .correct: CorrectionStep(model: model)
        case .done: DoneStep(model: model)
        }
    }
}
