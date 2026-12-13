import AppKit
import SouffleCore
import SouffleStorage

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    /// « Terminer la configuration… » : visible seulement tant qu'il manque une permission ou un compte.
    private weak var setupItem: NSMenuItem?
    private var controller: DictationController?
    private let history = HistoryStore()
    private lazy var progress = ProgressStore(seed: history.records)
    /// Une seule saisie des clés, pour les Réglages et la configuration guidée. Créée au premier usage, après `Credentials.preload()`.
    private lazy var keys = APIKeysForm()
    /// Le compte Souffle ; créé au premier usage, qui peut être un lien `souffle://` ouvert au lancement.
    private lazy var account = AccountModel(client: SouffleServer.accountClient())
    private lazy var onboardingWindow = OnboardingWindowController(account: account, keys: keys)
    /// Prise de notes des réunions : seulement quand le drapeau est allumé.
    private var notetaker: Notetaker? {
        didSet { homeWindow.notetaker(meetings: notetaker?.meetings) }
    }
    /// Ouvert au premier besoin (lancement avec le drapeau allumé, ou premier enregistrement).
    private var meetingStore: SQLiteMeetingStore?
    private lazy var homeWindow: HomeWindowController = {
        let window = HomeWindowController(history: history, progress: progress, keys: keys, account: account,
                                          meetings: notetaker?.meetings, storedMeetings: storedMeetings) { [weak self] in
            self?.onboardingWindow.show()
        }
        window.onLiveCorrectionChanged = { [weak self] in self?.liveCorrectionSettingsChanged() }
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
    // Correction en direct. Rien n'existe si le réglage est désactivé : ses lignes du menu restent cachées.
    private var liveCorrection: LiveCorrectionController?
    private let liveCorrectionStatusItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var keyObserver: LiveCorrectionKeyObserver?
    private var acceptTap: AcceptKeyTap?
    private var tapStatsTimer: Timer?
    private let keyTapMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let liveCorrectionMenu = LiveCorrectionMenu()
    private let liveCorrectionSeparator = NSMenuItem.separator()
    #if LIVE_CORRECTION_PROBE
    private var probe: LiveCorrectionProbe?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppFont.registerBundledFonts()
        NSApp.mainMenu = MainMenu.make()
        startLiveCorrectionKeyGate()
        setUpStatusItem()
        Credentials.preload()
        account.restore()
        if let session = Credentials.session {
            Task { await SouffleServer.transcriptionTokens.reportPending(session: session) }
        }
        storedMeetings.markInterruptedAtLaunch()
        if Preferences.notetakerEnabled {
            setNotetaker(enabled: true)
        } else {
            storedMeetings.keepPurging() // une seule lecture si aucune réunion n'est gardée
        }
        onboardingWindow.onFinish = { [weak self] in self?.homeWindow.show() }
        onboardingWindow.openOwnKeys = { [weak self] in self?.homeWindow.showOwnKeys() }

        let accepted = searchHotKey.register(.stored)
        homeWindow.searchShortcut(apply: { [weak self] in self?.searchHotKey.register($0) ?? false }, refused: !accepted)

        let controller = DictationController(history: history, progress: progress, openSettings: { [weak self] in self?.openSettings() })
        controller.onActiveChanged = { [weak self] active in self?.liveCorrection?.dictationActiveChanged(active) }
        controller.onRefused = { [weak self] in self?.dictationRefused($0) }
        controller.start()
        self.controller = controller

        // L'onboarding demande lui-même les permissions, au bon moment et avec une explication.
        if OnboardingModel.isNeeded {
            onboardingWindow.show()
        }
    }

    /// Session finie : le compte est relu, oublié s'il le faut, et la prochaine dictée proposera de se reconnecter.
    /// Essai terminé : la fenêtre le dit et propose la suite.
    private func dictationRefused(_ refusal: SouffleAPIError) {
        switch refusal {
        case .signedOut: account.refresh()
        case .trialOver: homeWindow.showTrialOver()
        default: break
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

    /// Quitter attend, au plus 3 s, les écritures de l'historique en cours (un effacement confirmé juste avant ⌘Q ne
    /// doit pas revenir au lancement suivant) et la fin d'une réunion enregistrée, gardée entière.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = TerminateReply()
        Task { [history, notetaker] in
            async let meetingClosed: Void? = notetaker?.closeForQuit()
            await history.flush()
            await meetingClosed
            reply.send()
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            reply.send()
        }
        return .terminateLater
    }

    /// `souffle://signin?token=…`, ouvert par la page du lien reçu par e-mail : la connexion se fait, et la
    /// configuration guidée (si elle est en cours) ou les Réglages s'ouvrent pour la montrer. L'adresse elle-même n'est jamais journalisée (elle porte le jeton).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let link = SignInLink(url: url) else {
                Log.account.notice("Ignored an address Souffle does not handle")
                continue
            }
            account.open(link)
            NSApp.activate()
            openSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
        stopLiveCorrection()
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
        menu.addItem(liveCorrectionSeparator)
        liveCorrectionMenu.items.forEach(menu.addItem)
        menu.addItem(liveCorrectionStatusItem)
        menu.addItem(keyTapMenuItem)
        liveCorrectionMenu.controller = { [weak self] in self?.liveCorrection }
        liveCorrectionMenu.onChange = { [weak self] in self?.homeWindow.liveCorrectionChanged() }
        updateLiveCorrectionMenu()
        #if LIVE_CORRECTION_PROBE
        if let probe { menu.addItem(probe.makeMenuItem()) }
        #endif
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

    // MARK: - Correction en direct

    /// Le tap n'est créé qu'au premier armement ; avec la touche Tab coupée, il n'est jamais créé.
    private func startLiveCorrectionKeyGate() {
        guard Preferences.liveCorrectionEnabled, liveCorrection == nil else { return }
        let liveCorrection = LiveCorrectionController()
        liveCorrection.onStatusChanged = { [weak self] status in self?.showLiveCorrectionStatus(status) }
        liveCorrection.onKeptWordsChanged = { [weak self] in self?.homeWindow.liveCorrectionChanged() }
        liveCorrection.onRulesChanged = { [weak self] in self?.homeWindow.liveCorrectionChanged() }
        liveCorrection.start()
        self.liveCorrection = liveCorrection
        let observer = LiveCorrectionKeyObserver(
            gesture: { CorrectionGesture.for(dictationKey: Preferences.dictationKey) },
            onKeystroke: { [weak liveCorrection] time, kind in liveCorrection?.keystroke(at: time, kind: kind) },
            onPlainTab: { [weak liveCorrection] time, isRepeat in liveCorrection?.plainTab(at: time, isRepeat: isRepeat) },
            onAcceptGesture: { [weak liveCorrection] _ in liveCorrection?.optionTapped() },
            onDismiss: { [weak liveCorrection] time in liveCorrection?.escape(at: time) },
            onUndo: { [weak liveCorrection] time in liveCorrection?.undo(at: time) },
            onFocusMoved: { [weak liveCorrection] _ in liveCorrection?.focusMoved() }
        )
        observer.wasArmed = { [weak self] time in self?.acceptTap?.wasArmed(atSeconds: time) ?? false }
        observer.start()
        keyObserver = observer
        if !Preferences.liveCorrectionKeyTapDisabled {
            acceptTap = makeAcceptTap()
        }
        updateLiveCorrectionMenu()
        tapStatsTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.logTapStats() }
        }
        #if LIVE_CORRECTION_PROBE
        probe = LiveCorrectionProbe(
            tap: { [weak self] in self?.acceptTap },
            replaceTap: { [weak self] callback in self?.replaceAcceptTap(callback: callback) },
            tabsSeen: { [weak self] in self?.keyObserver?.tabsSeenWhileArmed ?? 0 }
        )
        #endif
    }

    /// Tout ce que la correction en direct a créé disparaît d'un coup : contrôleur, moniteurs, tap, minuterie.
    private func stopLiveCorrection() {
        liveCorrection?.stop()
        liveCorrection = nil
        acceptTap?.stop()
        acceptTap = nil
        keyObserver?.stop()
        keyObserver = nil
        tapStatsTimer?.invalidate()
        tapStatsTimer = nil
        #if LIVE_CORRECTION_PROBE
        probe = nil
        #endif
        showLiveCorrectionStatus(nil)
        updateLiveCorrectionMenu()
    }

    /// Réglages › Correction a changé un réglage : allumer, éteindre, ou relire les modes.
    private func liveCorrectionSettingsChanged() {
        if Preferences.liveCorrectionEnabled, liveCorrection == nil {
            startLiveCorrectionKeyGate()
        } else if !Preferences.liveCorrectionEnabled, liveCorrection != nil {
            stopLiveCorrection()
        } else {
            liveCorrection?.reloadRules()
        }
    }

    private func updateLiveCorrectionMenu() {
        liveCorrectionMenu.update()
        let isOn = liveCorrection != nil
        liveCorrectionStatusItem.isEnabled = false
        if !isOn { liveCorrectionStatusItem.isHidden = true }
        keyTapMenuItem.isHidden = !isOn
        liveCorrectionSeparator.isHidden = !isOn
        keyTapMenuItem.target = self
        keyTapMenuItem.action = #selector(toggleAcceptTap)
        updateKeyTapMenuItem()
    }

    private func makeAcceptTap(callback: CGEventTapCallBack = AcceptKeyTap.callback) -> AcceptKeyTap {
        AcceptKeyTap(
            onAccept: { [weak self] swallowedAt in self?.acceptedWithTab(swallowedAt: swallowedAt) },
            onGiveUp: { [weak self] in self?.acceptTapGaveUp() },
            callback: callback
        )
    }

    private func acceptedWithTab(swallowedAt: Double) {
        #if LIVE_CORRECTION_PROBE
        // Armement continu de la sonde : aucun Tab n'est rendu ni appliqué, la mesure compte les Tab avalés.
        if let probe, probe.isArmingContinuously {
            Log.liveCorrection.info("correction accept gesture=tab outcome=probe")
            probe.tabAccepted()
            return
        }
        #endif
        liveCorrection?.tabAccepted(swallowedAt: swallowedAt)
    }

    #if LIVE_CORRECTION_PROBE
    /// Pour la sonde seulement ; jamais quand la touche Tab est coupée.
    private func replaceAcceptTap(callback: CGEventTapCallBack) {
        guard !Preferences.liveCorrectionKeyTapDisabled else { return }
        acceptTap?.stop()
        acceptTap = makeAcceptTap(callback: callback)
        updateKeyTapMenuItem()
    }
    #endif

    /// Abandon par le tap lui-même : mémorisé, pour qu'il ne soit jamais recréé sans l'accord de l'utilisateur.
    /// Un échec à la création n'est pas mémorisé : il peut venir d'une permission accordée plus tard.
    private func acceptTapGaveUp() {
        guard let reason = acceptTap?.givenUpReason else { return }
        Log.liveCorrection.error("correction tap given up reason=\(reason.rawValue, privacy: .public)")
        if reason != .unavailable {
            Preferences.liveCorrectionKeyTapDisabled = true
        }
        acceptTap = nil
        updateKeyTapMenuItem()
    }

    @objc private func toggleAcceptTap() {
        if let acceptTap {
            acceptTap.stop()
            self.acceptTap = nil
            Preferences.liveCorrectionKeyTapDisabled = true
            Log.liveCorrection.notice("correction tap stopped from the menu")
        } else {
            Preferences.liveCorrectionKeyTapDisabled = false
            acceptTap = makeAcceptTap()
            Log.liveCorrection.notice("correction tap re-enabled from the menu")
        }
        updateKeyTapMenuItem()
    }

    private func updateKeyTapMenuItem() {
        // Tab coupée, la touche de correction (jamais celle de la dictée) est le seul geste : la ligne la nomme.
        let gesture = CorrectionGesture.for(dictationKey: Preferences.dictationKey)
        keyTapMenuItem.title = acceptTap == nil
            ? "Touche Tab coupée, \(gesture.label) pour corriger — réactiver"
            : "Couper la touche Tab de la correction en direct"
        liveCorrection?.acceptTap = acceptTap
    }

    /// Après trois échecs de suite : la clé refusée ou le réseau absent, jusqu'à la prochaine réponse.
    private func showLiveCorrectionStatus(_ status: LiveCorrectionController.Status?) {
        liveCorrectionStatusItem.title = status?.menuTitle ?? ""
        liveCorrectionStatusItem.isHidden = status == nil
    }

    /// Comptes seulement, toutes les 10 s tant que le tap existe.
    private func logTapStats() {
        guard let acceptTap, acceptTap.exists else { return }
        let tabs = keyObserver?.tabsSeenWhileArmed ?? 0
        Log.liveCorrection.info("correction tap \(acceptTap.stats().logFields, privacy: .public) observerSawTab=\(tabs, privacy: .public)")
    }

    /// Sans compte, sans clés ou sans permissions, la configuration guidée est plus utile que les réglages.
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
        updateLiveCorrectionMenu()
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
