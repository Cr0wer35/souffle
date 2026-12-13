import AppKit

@MainActor
final class OnboardingWindowController {
    private let account: AccountModel
    private let keys: APIKeysForm
    private var window: AppWindow?
    private var model: OnboardingModel?
    /// Appelé quand l'utilisateur termine la configuration (ouvre la fenêtre principale).
    var onFinish: () -> Void = {}
    /// « J'ai déjà mes clés » : Réglages › Avancé.
    var openOwnKeys: () -> Void = {}

    /// `keys` : la saisie des clés partagée avec les Réglages, pour ne jamais réécrire une clé périmée.
    init(account: AccountModel, keys: APIKeysForm) {
        self.account = account
        self.keys = keys
    }

    func show() {
        let reopening = !(window?.isVisible ?? false)
        if reopening { keys.reload() }
        if window == nil {
            let model = OnboardingModel(account: account, keys: keys)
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
