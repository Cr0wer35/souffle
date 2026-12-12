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

    /// Les Réglages montrent si macOS a refusé le raccourci de la recherche.
    func searchShortcut(apply: @escaping (SearchShortcut) -> Bool, refused: Bool) {
        model.applySearchShortcut = apply
        model.searchShortcutRefused = refused
    }

    /// Le Notetaker s'allume ou s'éteint : l'onglet Réunions apparaît ou part.
    func notetaker(meetings: MeetingsModel?) {
        model.meetings = meetings
        if meetings == nil, model.tab == .meetings { model.tab = .settings }
    }

    /// Ce que font l'interrupteur du Notetaker et la durée de conservation, dans les Réglages.
    func notetakerSettings(toggle: @escaping (Bool) -> Void, retentionChanged: @escaping () -> Void) {
        model.onNotetakerToggle = toggle
        model.onRetentionChange = retentionChanged
    }

    /// Le compte rendu d'une réunion, dans l'onglet Réunions.
    func openMeeting(_ id: UUID) {
        model.meetings?.open(id)
        show(.meetings)
    }

    func open(_ target: PaletteItem.Target) {
        switch target {
        case .dictation(let id):
            model.historyBrowser.reveal(id)
            show(.history)
        case .page(let tab):
            show(tab)
        case .plume(let section):
            model.plumeSection = section
            show(.plume)
        case .recent:
            break
        }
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
