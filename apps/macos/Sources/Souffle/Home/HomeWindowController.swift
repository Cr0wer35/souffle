import AppKit

@MainActor
final class HomeWindowController {
    private let model: HomeModel
    private var window: AppWindow?

    init(history: HistoryStore, progress: ProgressStore, keys: APIKeysForm, openOnboarding: @escaping () -> Void) {
        model = HomeModel(history: history, progress: progress, keys: keys)
        model.openOnboarding = openOnboarding
    }

    /// Plume › Correction a changé un réglage de la correction en direct.
    var onLiveCorrectionChanged: () -> Void {
        get { model.onLiveCorrectionChanged }
        set { model.onLiveCorrectionChanged = newValue }
    }

    /// Un mot est entré dans le dictionnaire hors de la page (« Ne plus corriger ce mot »).
    func dictionaryChanged() {
        model.dictionaryText = Preferences.dictionary.joined(separator: ", ")
    }

    /// Un choix de correction a changé hors de la page (menu, retrait « Sur demande »).
    func liveCorrectionChanged() {
        model.reloadCorrection()
    }

    /// Les Réglages montrent si macOS a refusé le raccourci de la recherche.
    func searchShortcut(apply: @escaping (SearchShortcut) -> Bool, refused: Bool) {
        model.applySearchShortcut = apply
        model.searchShortcutRefused = refused
    }

    /// Ouvre ce que la recherche a trouvé.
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
        if !(window?.isVisible ?? false) {
            model.keys.reload()
            model.reloadCorrection()
        }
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
