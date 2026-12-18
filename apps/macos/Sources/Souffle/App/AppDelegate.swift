import AppKit
import SouffleCore
import SouffleStorage

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    /// « Terminer la configuration… » : visible seulement tant qu'il manque une permission ou un compte.
    private weak var setupItem: NSMenuItem?
    /// « Mettre à jour Souffle… » : visible seulement quand une version plus récente est sortie.
    private weak var updateItem: NSMenuItem?
    private var controller: DictationController?
    private let history = HistoryStore()
    private lazy var progress = ProgressStore(seed: history.records)
    /// Le compte Souffle ; créé au premier usage, qui peut être un lien `souffle://` ouvert au lancement.
    private lazy var account = AccountModel(client: SouffleServer.accountClient())
    /// La progression envoyée au compte, et retrouvée sur un autre Mac.
    private lazy var progressSync = ProgressSync(store: progress, account: account, client: SouffleServer.accountClient())
    private lazy var onboardingWindow = OnboardingWindowController(account: account)
    /// Prise de notes des réunions : seulement quand le drapeau est allumé.
    private var notetaker: Notetaker? {
        didSet { homeWindow.notetaker(meetings: notetaker?.meetings) }
    }
    /// Les notes tapées sur une réunion, jusqu'à ce que le disque les prenne : Notetaker éteint, elles sont encore là.
    private lazy var userNotes = makeUserNotes()
    /// Ouvert au premier besoin (lancement avec le drapeau allumé, ou premier enregistrement).
    private var meetingStore: SQLiteMeetingStore?
    private lazy var homeWindow: HomeWindowController = {
        let window = HomeWindowController(history: history, progress: progress, account: account,
                                          meetings: notetaker?.meetings, storedMeetings: storedMeetings) { [weak self] in
            self?.onboardingWindow.show()
        }
        window.onLiveCorrectionChanged = { [weak self] in self?.liveCorrectionSettingsChanged() }
        window.correctionTab { [weak self] in self?.setAcceptTap(on: $0) }
        window.notetakerToggle { [weak self] in self?.setNotetaker(enabled: $0) }
        window.onboardingStep { [weak self] in self?.onboardingWindow.show(only: $0) }
        window.recordingTabSize { [weak self] in self?.notetaker?.setTabSize($0) }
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
    /// La recherche (⌘K), dans Souffle seulement.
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
    /// La touche de correction, quand c'est une combinaison.
    private lazy var correctionHotKey = GlobalHotKey { [weak self] in self?.liveCorrection?.correctionKeyPressed() }
    // Correction en direct. Rien n'existe si le réglage est désactivé : sa ligne du menu reste cachée.
    private var liveCorrection: LiveCorrectionController?
    private var keyObserver: LiveCorrectionKeyObserver?
    private var acceptTap: AcceptKeyTap?
    private var tapStatsTimer: Timer?
    private let liveCorrectionMenu = LiveCorrectionMenu()
    private let liveCorrectionSeparator = NSMenuItem.separator()
    #if LIVE_CORRECTION_PROBE
    private var probe: LiveCorrectionProbe?
    private let webFieldProbe = WebFieldProbe()
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppFont.registerBundledFonts()
        NSApp.mainMenu = MainMenu.make()
        startLiveCorrectionKeyGate()
        setUpStatusItem()
        Credentials.preload()
        progressSync.start()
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
        onboardingWindow.onTurnOnCorrection = { [weak self] in self?.homeWindow.turnOnCorrection() }
        onboardingWindow.onFinish = { [weak self] in self?.homeWindow.show() }
        if !OnboardingModel.isNeeded { LaunchAtLogin.turnOnOnce() } // ceux qui l'ont fini avant que ce soit d'office

        declareCorrectionKey()

        let controller = DictationController(history: history, progress: progress, openSettings: { [weak self] in self?.openSettings() })
        controller.onActiveChanged = { [weak self] active in self?.liveCorrection?.dictationActiveChanged(active) }
        controller.onPasted = { [weak self] in self?.liveCorrection?.dictated($0) }
        controller.onRewritten = { [weak self] in
            self?.homeWindow.rewroteByVoice()
            self?.onboardingWindow.rewroteByVoice()
        }
        controller.onRefused = { [weak self] in self?.dictationRefused($0) }
        controller.onListeningChanged = { [weak self] in self?.notetaker?.setDictating($0) }
        controller.isMeetingRecording = { [weak self] in self?.notetaker?.isRecording ?? false }
        controller.start()
        self.controller = controller
        UpdateNotice.shared.watch()

        // L'onboarding demande lui-même les permissions, au bon moment et avec une explication.
        if OnboardingModel.isNeeded {
            onboardingWindow.show()
        }
    }

    /// Session finie : le compte est relu, oublié s'il le faut, et la prochaine dictée proposera de se reconnecter.
    /// Semaine gratuite utilisée : la fenêtre le dit et propose la suite.
    private func dictationRefused(_ refusal: SouffleAPIError) {
        switch refusal {
        case .signedOut: account.refresh()
        case .weeklyLimitReached: homeWindow.showWeekUsedUp()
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
    /// doit pas revenir au lancement suivant), les notes tapées et la fin d'une réunion enregistrée, gardée entière.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let reply = TerminateReply()
        Task { [history, notetaker, userNotes] in
            async let typed: Void = userNotes.flush()
            async let meetingClosed: Void? = notetaker?.closeForQuit()
            await history.flush()
            await typed
            await meetingClosed
            await userNotes.flush() // celles que l'enregistrement n'a pas pu écrire
            reply.send()
        }
        Task {
            try? await Task.sleep(for: .seconds(3))
            reply.send()
        }
        return .terminateLater
    }

    /// `souffle://signin?token=…`, ouvert par la page du lien reçu par e-mail : la connexion se fait, et la
    /// configuration guidée (si elle est en cours) ou Réglages › Compte s'ouvrent pour la montrer. L'adresse elle-même n'est
    /// jamais journalisée (elle porte le jeton).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if let link = BillingLink(url: url) {
                NSApp.activate()
                homeWindow.cameBackFromStripe(link)
                continue
            }
            guard let link = SignInLink(url: url) else {
                Log.account.notice("Ignored an address Souffle does not handle")
                continue
            }
            account.open(link)
            NSApp.activate()
            openSettings(.account)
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

        // Huit lignes au plus : le reste est dans la fenêtre. Le Notetaker y ajoute la sienne, sous « Ouvrir Souffle ».
        let menu = NSMenu()
        menu.addItem(withTitle: "Ouvrir Souffle", action: #selector(openHome), keyEquivalent: "o").target = self
        menu.addItem(liveCorrectionSeparator)
        menu.addItem(liveCorrectionMenu.item)
        menu.addItem(.separator())
        let setup = menu.addItem(withTitle: "Terminer la configuration…", action: #selector(openOnboarding), keyEquivalent: "")
        setup.target = self
        setupItem = setup
        let update = menu.addItem(withTitle: "Mettre à jour Souffle…", action: #selector(openUpdatePage), keyEquivalent: "")
        update.target = self
        updateItem = update
        menu.addItem(withTitle: "Réglages…", action: #selector(openSettingsFromMenu), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quitter Souffle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        connectLiveCorrectionMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private func connectLiveCorrectionMenu() {
        liveCorrectionMenu.controller = { [weak self] in self?.liveCorrection }
        liveCorrectionMenu.onChange = { [weak self] in self?.homeWindow.liveCorrectionChanged() }
        liveCorrectionMenu.onOpenSettings = { [weak self] in self?.homeWindow.open(.settings(.correction)) }
        liveCorrectionMenu.isTabOn = { [weak self] in self?.acceptTap != nil }
        liveCorrectionMenu.onToggleTab = { [weak self] in self?.toggleAcceptTap() }
        #if LIVE_CORRECTION_PROBE
        liveCorrectionMenu.append(webFieldProbe.makeMenuItem())
        if let probe { liveCorrectionMenu.append(probe.makeMenuItem()) }
        #endif
        updateLiveCorrectionMenu()
    }

    // MARK: - Réunions (drapeau `notetakerEnabled`)

    private func makeUserNotes() -> UserNoteDrafts {
        UserNoteDrafts { [unowned self] text, id in try await self.openMeetingStore().saveUserNotes(text, for: id) }
    }

    /// Allume ou éteint le Notetaker (Réglages) sans relance : l'onglet Réunions, la détection et le menu suivent.
    private func setNotetaker(enabled: Bool) {
        if enabled, notetaker == nil {
            notetaker = Notetaker(openStore: { [unowned self] in try self.openMeetingStore() }, userNotes: userNotes,
                                  statusItem: statusItem, openSettings: { [weak self] in self?.openSettings() },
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

    @objc private func openHome() {
        homeWindow.show(.home)
    }

    @objc func toggleSearch() {
        palette.toggle()
    }

    @objc private func openOnboarding() {
        onboardingWindow.show()
    }

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    @objc private func openUpdatePage() {
        UpdateNotice.shared.openPage()
    }

    // MARK: - Correction en direct

    /// Le tap n'est créé qu'au premier armement ; avec la touche Tab coupée, il n'est jamais créé.
    private func startLiveCorrectionKeyGate() {
        guard Preferences.liveCorrectionEnabled, liveCorrection == nil else { return }
        let liveCorrection = LiveCorrectionController()
        liveCorrection.onStatusChanged = { [weak self] status in self?.showLiveCorrectionStatus(status) }
        liveCorrection.onKeptWordsChanged = { [weak self] in self?.homeWindow.liveCorrectionChanged() }
        liveCorrection.start()
        self.liveCorrection = liveCorrection
        let observer = LiveCorrectionKeyObserver(
            gesture: { Preferences.correctionGesture },
            onKeystroke: { [weak liveCorrection] time, kind in liveCorrection?.keystroke(at: time, kind: kind) },
            onPlainTab: { [weak liveCorrection] time, isRepeat in liveCorrection?.plainTab(at: time, isRepeat: isRepeat) },
            onAcceptGesture: { [weak liveCorrection] _ in liveCorrection?.correctionKeyPressed() },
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
        acceptTapChanged()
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
        correctionHotKey.unregister()
        keyObserver?.stop()
        keyObserver = nil
        tapStatsTimer?.invalidate()
        tapStatsTimer = nil
        #if LIVE_CORRECTION_PROBE
        probe = nil
        #endif
        showLiveCorrectionStatus(nil)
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
        declareCorrectionKey()
    }

    /// Une combinaison n'est prise aux autres apps que pendant que la correction en direct est allumée.
    private func declareCorrectionKey() {
        correctionHotKey.unregister()
        guard liveCorrection != nil, let keys = Preferences.correctionGesture.combination else {
            homeWindow.isCorrectionKeyRefused = false
            return
        }
        homeWindow.isCorrectionKeyRefused = !correctionHotKey.register(keys)
    }

    private func updateLiveCorrectionMenu() {
        liveCorrectionMenu.update()
        liveCorrectionSeparator.isHidden = liveCorrection == nil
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
        acceptTapChanged()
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
        acceptTapChanged()
        homeWindow.liveCorrectionChanged()
    }

    /// Depuis le menu : la page le relit.
    private func toggleAcceptTap() {
        setAcceptTap(on: acceptTap == nil)
        homeWindow.liveCorrectionChanged()
    }

    private func setAcceptTap(on: Bool) {
        Preferences.liveCorrectionKeyTapDisabled = !on
        Log.liveCorrection.notice("correction tap \(on ? "on" : "off", privacy: .public), chosen by the user")
        guard liveCorrection != nil, on != (acceptTap != nil) else { return }
        acceptTap?.stop()
        acceptTap = on ? makeAcceptTap() : nil
        acceptTapChanged()
    }

    private func acceptTapChanged() {
        liveCorrection?.acceptTap = acceptTap
        updateLiveCorrectionMenu()
    }

    /// Après trois échecs de suite : le compte refusé ou le réseau absent, jusqu'à la prochaine réponse.
    private func showLiveCorrectionStatus(_ status: LiveCorrectionController.Status?) {
        liveCorrectionMenu.status = status
        updateLiveCorrectionMenu()
    }

    /// Comptes seulement, toutes les 10 s tant que le tap existe.
    private func logTapStats() {
        guard let acceptTap, acceptTap.exists else { return }
        let tabs = keyObserver?.tabsSeenWhileArmed ?? 0
        Log.liveCorrection.info("correction tap \(acceptTap.stats().logFields, privacy: .public) observerSawTab=\(tabs, privacy: .public)")
    }

    /// Sans compte ou sans permissions, la configuration guidée est plus utile que les réglages.
    private func openSettings(_ section: SettingsSection? = nil) {
        if OnboardingModel.isNeeded {
            onboardingWindow.show()
        } else if let section {
            homeWindow.open(.settings(section))
        } else {
            homeWindow.show(.settings)
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Relu à chaque ouverture du menu : l'app au premier plan a pu changer, et une fois tout réglé, la configuration
    /// guidée n'est plus proposée.
    func menuNeedsUpdate(_ menu: NSMenu) {
        setupItem?.isHidden = !OnboardingModel.isNeeded
        updateItem?.isHidden = UpdateNotice.shared.version == nil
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
