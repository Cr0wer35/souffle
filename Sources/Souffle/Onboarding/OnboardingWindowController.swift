import AppKit

@MainActor
final class OnboardingWindowController {
    private var window: AppWindow?

    func show() {
        if window == nil {
            let model = OnboardingModel()
            let window = AppWindow(title: "Bienvenue dans Souffle", transparentTitlebar: true, rootView: OnboardingView(model: model))
            model.onFinish = { [weak window] in window?.close() }
            self.window = window
        }
        window?.show()
    }
}
