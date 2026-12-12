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
    /// Prise de notes des réunions : créée seulement quand le drapeau est allumé.
    private var recorder: MeetingRecorder?
    private var recordingPanel: RecordingPanel?
    private var callWatcher: CallWatcher?
    private weak var recordItem: NSMenuItem?
    /// Ouvert au premier besoin (lancement avec le drapeau allumé, ou premier enregistrement).
    private var meetingStore: SQLiteMeetingStore?
    private lazy var homeWindow = HomeWindowController(history: history, progress: progress, keys: keys,
                                                       meetings: meetings) { [weak self] in
        self?.onboardingWindow.show()
    }
    /// L'index de la recherche, ouvert au premier ⌘K, après l'historique qui crée et migre `souffle.db`.
    private var searchIndex: SouffleSearch?
    /// La recherche partout.
    private lazy var palette: PaletteController = {
        let model = PaletteModel(history: history) { [weak self] in self?.openSearchIndex() }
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
        if Preferences.notetakerEnabled { setUpMeetings() }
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

    /// L'onglet Réunions et l'écriture des notes, drapeau allumé seulement, sur les réunions de `souffle.db`.
    private lazy var meetings: MeetingsModel? = {
        guard Preferences.notetakerEnabled else { return nil }
        let writer = MeetingNotesWriter(openStore: { [unowned self] in try self.openMeetingStore() },
                                        apiKey: { Credentials.get(.anthropic) ?? "" },
                                        languageCode: { Preferences.languageCode.isEmpty ? nil : Preferences.languageCode })
        return MeetingsModel(openStore: { [unowned self] in try self.openMeetingStore() },
                             writeNotes: { await writer.write(for: $0) })
    }()

    private func setUpMeetings() {
        let recorder = MeetingRecorder(makeStore: { [unowned self] in try self.openMeetingStore() }, makeTranscriber: {
            ScribeLiveSession(apiKey: Credentials.get(.transcription) ?? "",
                              languageCode: Preferences.languageCode.isEmpty ? nil : Preferences.languageCode,
                              keyterms: PersonalDictionary.keyterms(from: Preferences.dictionary))
        }, requestNotes: { [weak self] id in
            Task { await self?.writeNotes(afterRecording: id) }
        })
        let panel = RecordingPanel()
        panel.follow(recorder)
        self.recorder = recorder
        recordingPanel = panel
        watchCalls(recorder: recorder, panel: panel)

        if let menu = statusItem?.menu {
            let item = NSMenuItem(title: Self.recordTitle(recording: false), action: #selector(toggleRecording), keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: 2)
            menu.insertItem(.separator(), at: 3)
            recordItem = item
        }
        followRecorderInMenuBar()
        markInterruptedRecordings()
    }

    /// Les notes d'une réunion qui vient d'être enregistrée ; écrites, la carte « Compte rendu prêt » les annonce sur
    /// le bord droit, sauf si un nouvel enregistrement a commencé. Un échec se lit dans l'onglet Réunions.
    private func writeNotes(afterRecording id: UUID) async {
        guard let meetings else { return }
        await meetings.writeNotes(for: id)
        guard recorder?.isRecording == false, let record = try? await openMeetingStore().load(id),
              record.notes != nil, record.notesFailure == nil else { return }
        let detail = [MeetingLabels.duration(of: record), MeetingLabels.actions(of: record)].compactMap { $0 }.joined(separator: " · ")
        recordingPanel?.notesReady(detail: detail) { [weak self] in self?.homeWindow.openMeeting(id) }
    }

    /// Au début d'un appel, la carte « Prendre des notes ? » ; à la fin d'un appel enregistré, l'arrêt.
    private func watchCalls(recorder: MeetingRecorder, panel: RecordingPanel) {
        let watcher = CallWatcher { [weak recorder] in recorder?.isRecording ?? false }
        panel.follow(offers: { [weak self] platform in
            self?.startRecording(platform: platform)
        }, decline: { [weak watcher] in
            watcher?.decline()
        })
        watcher.start { [weak panel, weak recorder] action in
            switch action {
            case .offer(let call):
                panel?.offer(call.platform)
            case .withdraw:
                panel?.withdrawOffer()
            case .callEnded:
                recorder?.callEnded()
            }
        }
        callWatcher = watcher
    }

    /// Toujours après `HistoryStore` (créé avec l'`AppDelegate`), qui crée et migre le fichier au lancement.
    private func openMeetingStore() throws -> SQLiteMeetingStore {
        if let meetingStore { return meetingStore }
        let store = try SouffleDatabase.meetings()
        meetingStore = store
        return store
    }

    /// Une réunion restée « en cours » au lancement a été coupée par un plantage ou un arrêt forcé.
    private func markInterruptedRecordings() {
        Task {
            do {
                let count = try await openMeetingStore().markInterruptedRecordings()
                if count > 0 { Log.meetings.notice("\(count, privacy: .public) recordings marked interrupted at launch") }
            } catch {
                Log.meetings.error("Meeting store unavailable at launch: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    @objc private func toggleRecording() {
        guard let recorder else { return }
        if recorder.isRecording {
            recorder.stop()
        } else {
            startRecording(platform: nil)
        }
    }

    private func startRecording(platform: CallPlatform?) {
        guard let recorder, !recorder.isRecording else { return }
        if Credentials.get(.transcription)?.isEmpty == false {
            recorder.start(platform: platform)
        } else {
            openSettings() // sans clé ElevenLabs, rien ne serait transcrit
        }
    }

    /// Point rouge dans la barre des menus pendant que le son est capté.
    private func followRecorderInMenuBar() {
        guard let recorder else { return }
        withObservationTracking {
            let capturing = recorder.status == .recording || recorder.status == .reconnecting
            statusItem?.button?.image = capturing ? LogoImage.menuBarRecording() : LogoImage.menuBarTemplate()
        } onChange: { [weak self] in
            Task { @MainActor in self?.followRecorderInMenuBar() }
        }
    }

    private static func recordTitle(recording: Bool) -> String {
        recording ? "Arrêter l’enregistrement" : "Enregistrer une réunion"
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
        recordItem?.title = Self.recordTitle(recording: recorder?.isRecording ?? false)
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
