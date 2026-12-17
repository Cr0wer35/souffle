import AppKit
import SouffleCore

@MainActor
final class OnboardingWindowController {
    private let account: AccountModel
    private var window: AppWindow?
    private var model: OnboardingModel?
    /// Appelé quand l'utilisateur termine la configuration (ouvre la fenêtre principale).
    var onFinish: () -> Void = {}
    /// « Activer la correction » : l'allume comme l'interrupteur des Réglages.
    var onTurnOnCorrection: () -> Void = {}

    init(account: AccountModel) {
        self.account = account
    }

    func rewroteByVoice() {
        model?.rewroteByVoice()
    }

    /// `step` : cette étape seule, depuis « À découvrir » ; son bouton referme la fenêtre.
    func show(only step: OnboardingStep? = nil) {
        let reopening = !(window?.isVisible ?? false)
        if window == nil {
            let model = OnboardingModel(account: account)
            model.prepareForDisplay()
            model.onTurnOnCorrection = { [weak self] in self?.onTurnOnCorrection() }
            self.model = model
            let window = AppWindow(title: "Bienvenue dans Souffle", transparentTitlebar: true, rootView: OnboardingView(model: model))
            model.onFinish = { [weak self, weak window] in
                window?.close()
                self?.onFinish()
            }
            self.window = window
        }
        if reopening || step != nil || model?.hasLostSomething == true { model?.prepareForDisplay(only: step) }
        window?.show()
    }
}
