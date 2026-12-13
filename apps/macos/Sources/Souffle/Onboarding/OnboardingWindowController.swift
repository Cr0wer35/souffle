import AppKit

@MainActor
final class OnboardingWindowController {
    private let account: AccountModel
    private var window: AppWindow?
    private var model: OnboardingModel?
    /// Appelé quand l'utilisateur termine la configuration (ouvre la fenêtre principale).
    var onFinish: () -> Void = {}
    /// « J'ai déjà mes clés » : Réglages › Avancé.
    var openOwnKeys: () -> Void = {}

    init(account: AccountModel) {
        self.account = account
    }

    func show() {
        let reopening = !(window?.isVisible ?? false)
        if window == nil {
            let model = OnboardingModel(account: account)
            model.prepareForDisplay()
            self.model = model
            let window = AppWindow(title: "Bienvenue dans Souffle", transparentTitlebar: true, rootView: OnboardingView(model: model))
            model.onFinish = { [weak self, weak window] in
                window?.close()
                self?.onFinish()
            }
            model.openOwnKeys = { [weak self] in self?.openOwnKeys() }
            self.window = window
        }
        if reopening { model?.prepareForDisplay() }
        window?.show()
    }
}
