import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    /// « Terminer la configuration… » : visible seulement tant qu'il manque une permission ou une clé.
    private weak var setupItem: NSMenuItem?
    private var controller: DictationController?
    private let history = HistoryStore()
    private lazy var progress = ProgressStore(seed: history.records)
    /// Une seule saisie des clés pour l'onboarding et les Réglages : l'une ne réécrit jamais une clé
    /// changée dans l'autre. Créée au premier usage, après `Credentials.preload()`.
    private lazy var keys = APIKeysForm()
    private lazy var onboardingWindow = OnboardingWindowController(keys: keys)
    private lazy var homeWindow = HomeWindowController(history: history, progress: progress, keys: keys) { [weak self] in
        self?.onboardingWindow.show()
    }
    /// La recherche partout. Ouverte après l'historique, qui crée et migre `souffle.db` au lancement.
    private lazy var palette: PaletteController = {
        let search = try? SouffleDatabase.search()
        let model = PaletteModel(history: history) { search }
        model.onOpen = { [weak self] target in
            NSApp.activate()
            self?.homeWindow.open(target)
        }
        return PaletteController(model: model)
    }()
    private lazy var searchHotKey = GlobalHotKey { [weak self] in self?.palette.toggle() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppFont.registerBundledFonts()
        NSApp.applicationIconImage = LogoImage.appIcon()
        NSApp.mainMenu = MainMenu.make()
        setUpStatusItem()
        Credentials.preload()
        onboardingWindow.onFinish = { [weak self] in self?.homeWindow.show() }

        let accepted = searchHotKey.register(.stored)
        homeWindow.searchShortcut(apply: { [weak self] in self?.searchHotKey.register($0) ?? false }, refused: !accepted)

        let controller = DictationController(history: history, progress: progress, openSettings: { [weak self] in self?.openSettings() })
        controller.start()
        self.controller = controller

        // L'onboarding demande lui-même les permissions, au bon moment et avec une explication.
        if OnboardingModel.isNeeded {
            onboardingWindow.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
    }

    /// Clic sur l'icône Souffle dans le Dock ou le Finder : la fenêtre principale.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { homeWindow.show() }
        return true
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = LogoImage.menuBarTemplate()
        item.button?.setAccessibilityLabel("Souffle")

        let menu = NSMenu()
        menu.addItem(withTitle: Self.holdHint, action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        menu.addItem(withTitle: "Ouvrir Souffle", action: #selector(openHome), keyEquivalent: "o").target = self
        menu.addItem(withTitle: "Réglages…", action: #selector(openSettingsFromMenu), keyEquivalent: ",").target = self
        let setup = menu.addItem(withTitle: "Terminer la configuration…", action: #selector(openOnboarding), keyEquivalent: "")
        setup.target = self
        setupItem = setup
        menu.delegate = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter Souffle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private static var holdHint: String {
        "Maintenez \(Preferences.dictationKey.label) pour dicter"
    }

    @objc private func openHome() {
        homeWindow.show(.home)
    }

    @objc private func openOnboarding() {
        onboardingWindow.show()
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    /// Sans clés ni permissions, la configuration guidée est plus utile que les réglages.
    private func openSettings() {
        if OnboardingModel.isNeeded {
            onboardingWindow.show()
        } else {
            homeWindow.show(.settings)
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Relu à chaque ouverture du menu : la touche de dictée a pu changer dans les Réglages, et une fois tout
    /// réglé, la configuration guidée n'est plus proposée.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items.first?.title = Self.holdHint
        setupItem?.isHidden = !OnboardingModel.isNeeded
    }
}
