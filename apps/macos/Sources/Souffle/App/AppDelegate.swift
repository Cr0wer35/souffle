import AppKit
import SouffleCore
import SouffleStorage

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
    /// Prise de notes des réunions : seulement quand le drapeau est allumé.
    private var notetaker: Notetaker? {
        didSet { homeWindow.notetaker(meetings: notetaker?.meetings) }
    }
    /// Ouvert au premier besoin (lancement avec le drapeau allumé, ou premier enregistrement).
    private var meetingStore: SQLiteMeetingStore?
    private lazy var homeWindow: HomeWindowController = {
        let window = HomeWindowController(history: history, progress: progress, keys: keys,
                                          meetings: notetaker?.meetings, storedMeetings: storedMeetings) { [weak self] in
            self?.onboardingWindow.show()
        }
        window.notetakerToggle { [weak self] in self?.setNotetaker(enabled: $0) }
        return window
    }()

    /// Les réunions gardées, Notetaker éteint compris : la purge de conservation et « Supprimer toutes les réunions ».
    private lazy var storedMeetings: StoredMeetings = {
        let stored = StoredMeetings(openStore: { [unowned self] in try self.openMeetingStore() },
                                    notetakerOn: { Preferences.notetakerEnabled })
        stored.onDelete = { [weak self] in await self?.notetaker?.meetings.reload() }
        return stored
    }()
    /// L'index de la recherche, ouvert au premier ⌘K, après l'historique qui crée et migre `souffle.db`.
    private var searchIndex: SouffleSearch?
    /// La recherche partout.
    private lazy var palette: PaletteController = {
        let model = PaletteModel(history: history, tabs: { [weak self] in
            HomeModel.Tab.available(notetaker: self?.notetaker != nil)
        }) { [weak self] in self?.openSearchIndex() }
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
        storedMeetings.markInterruptedAtLaunch()
        if Preferences.notetakerEnabled {
            setNotetaker(enabled: true)
        } else {
            storedMeetings.keepPurging() // une seule lecture si aucune réunion n'est gardée
        }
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

    /// Un échec (fichier verrouillé un instant) est réessayé à la recherche suivante, et journalisé.
    private func openSearchIndex() -> SouffleSearch? {
        if let searchIndex { return searchIndex }
        do {
            searchIndex = try SouffleDatabase.search()
        } catch {
            Log.search.error("Search index unavailable: \(error.localizedDescription, privacy: .public)")
        }
        return searchIndex
    }

    /// Quitter attend les écritures de l'historique en cours (au plus 3 s) : un effacement confirmé juste avant ⌘Q
    /// ne doit pas revenir au lancement suivant.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = TerminateReply()
        Task { [history] in
            await history.flush()
            reply.send()
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            reply.send()
        }
        return .terminateLater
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

    // MARK: - Réunions (drapeau `notetakerEnabled`)

    /// Allume ou éteint le Notetaker (Réglages) sans relance : l'onglet Réunions, la détection et le menu suivent.
    private func setNotetaker(enabled: Bool) {
        if enabled, notetaker == nil {
            notetaker = Notetaker(openStore: { [unowned self] in try self.openMeetingStore() }, statusItem: statusItem,
                                  openSettings: { [weak self] in self?.openSettings() },
                                  openMeeting: { [weak self] id in self?.homeWindow.openMeeting(id) },
                                  recordingClosed: { [weak self] in Task { await self?.storedMeetings.refresh() } })
            storedMeetings.keepPurging()
        } else if !enabled, let notetaker {
            notetaker.shutDown()
            self.notetaker = nil
        }
    }

    /// Toujours après `HistoryStore` (créé avec l'`AppDelegate`), qui crée et migre le fichier au lancement.
    private func openMeetingStore() throws -> SQLiteMeetingStore {
        if let meetingStore { return meetingStore }
        let store = try SouffleDatabase.meetings()
        meetingStore = store
        return store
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
        notetaker?.refreshMenu()
    }
}

/// Répond une seule fois à `applicationShouldTerminate`, au premier des deux : écritures finies ou délai écoulé.
@MainActor
private final class TerminateReply {
    private var sent = false

    func send() {
        guard !sent else { return }
        sent = true
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}
