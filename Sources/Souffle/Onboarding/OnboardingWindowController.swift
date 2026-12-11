import AppKit

@MainActor
final class OnboardingWindowController {
    private var window: AppWindow?
    /// Appelé quand l'utilisateur termine la configuration (ouvre la fenêtre principale).
    var onFinish: () -> Void = {}

    func show() {
        if window == nil {
            let model = OnboardingModel()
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
