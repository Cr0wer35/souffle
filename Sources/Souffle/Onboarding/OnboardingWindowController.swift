import AppKit

@MainActor
final class OnboardingWindowController {
    private let keys: APIKeysForm
    private var window: AppWindow?
    /// Appelé quand l'utilisateur termine la configuration (ouvre la fenêtre principale).
    var onFinish: () -> Void = {}

    /// `keys` : la saisie des clés partagée avec les Réglages, pour ne jamais réécrire une clé périmée.
    init(keys: APIKeysForm) {
        self.keys = keys
    }

    func show() {
        if !(window?.isVisible ?? false) { keys.reload() }
        if window == nil {
            let model = OnboardingModel(keys: keys)
            let window = AppWindow(title: "Bienvenue dans Souffle", transparentTitlebar: true, rootView: OnboardingView(model: model))
            model.onFinish = { [weak self, weak window] in
                window?.close()
                self?.onFinish()
            }
            self.window = window
        }
        window?.show()
    }
}
