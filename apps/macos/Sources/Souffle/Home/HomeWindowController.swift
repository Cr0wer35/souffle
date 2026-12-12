import AppKit

@MainActor
final class HomeWindowController {
    private let model: HomeModel
    private var window: AppWindow?

    init(history: HistoryStore, progress: ProgressStore, keys: APIKeysForm, meetings: MeetingsModel?,
         openOnboarding: @escaping () -> Void) {
        model = HomeModel(history: history, progress: progress, keys: keys, meetings: meetings)
        model.openOnboarding = openOnboarding
    }

    func show(_ tab: HomeModel.Tab = .home) {
        model.tab = tab
        if !(window?.isVisible ?? false) { model.keys.reload() }
        if window == nil {
            window = AppWindow(title: "Souffle", transparentTitlebar: true,
                               resizing: .init(size: HomeView.minimumSize, autosaveName: "SouffleHome"),
                               rootView: HomeView(model: model))
        }
        let wasVisible = window?.isVisible ?? false
        window?.show()
        if !wasVisible { Task { await model.replayReveal() } }
    }
}
