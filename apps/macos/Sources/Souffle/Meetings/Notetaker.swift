import AppKit
import SouffleCore

/// Le Notetaker allumé : l'onglet Réunions et l'écriture des notes, l'enregistreur, le bord droit (carte d'appel,
/// languette), la détection des appels et l'entrée du menu. Créé quand le drapeau
/// s'allume ; `shutDown()` arrête tout quand il s'éteint, et les réunions enregistrées restent.
///
/// Rien ne capte ni ne demande de permission avant le premier enregistrement.
@MainActor
final class Notetaker {
    let meetings: MeetingsModel
    private let recorder: MeetingRecorder
    private let panel = RecordingPanel()
    private let watcher: CallWatcher
    private let openStore: () throws -> any MeetingStore
    private let openSettings: () -> Void
    private let openMeeting: (UUID) -> Void
    private weak var statusButton: NSStatusBarButton?
    private weak var menu: NSMenu?
    private var menuItem: NSMenuItem?
    private var running = true

    /// `openStore` : toujours après `HistoryStore`, qui crée et migre `souffle.db` au lancement.
    /// `recordingClosed` : une réunion enregistrée vient d'être fermée (les réunions gardées ont changé).
    init(openStore: @escaping () throws -> any MeetingStore, statusItem: NSStatusItem?,
         openSettings: @escaping () -> Void, openMeeting: @escaping (UUID) -> Void,
         recordingClosed: @escaping () -> Void) {
        self.openStore = openStore
        self.openSettings = openSettings
        self.openMeeting = openMeeting
        statusButton = statusItem?.button
        menu = statusItem?.menu

        let writer = MeetingNotesWriter(openStore: openStore, access: { Credentials.access },
                                        languageCode: { Preferences.languageCode.isEmpty ? nil : Preferences.languageCode })
        meetings = MeetingsModel(openStore: openStore, writeNotes: { await writer.write(for: $0) })
        var requestNotes: (UUID) -> Void = { _ in }
        recorder = MeetingRecorder(makeStore: openStore, makeTranscriber: {
            ScribeLiveSession(connector: ScribeConnector(access: Credentials.access),
                              languageCode: Preferences.languageCode.isEmpty ? nil : Preferences.languageCode,
                              keyterms: PersonalDictionary.keyterms(from: Preferences.dictionary))
        }, requestNotes: { requestNotes($0) }, closed: recordingClosed)
        watcher = CallWatcher { [recorder] in recorder.isRecording }
        requestNotes = { [weak self] id in
            let awake = StayAwake("Writing meeting notes")
            Task {
                defer { awake.end() }
                await self?.writeNotes(afterRecording: id)
            }
        }

        meetings.startRecording = { [weak self] in self?.startRecording(platform: nil) }
        meetings.stopRecording = { [recorder] in recorder.stop() }
        panel.follow(recorder)
        watchCalls()
        addMenuItem()
        followRecorder()
    }

    /// Le drapeau s'éteint : plus de détection, plus de carte, plus d'entrée de menu. Les Réglages n'éteignent pas
    /// pendant un enregistrement ni sa fermeture (`MeetingsModel.isRecording`).
    func shutDown() {
        running = false
        watcher.stop()
        panel.hide()
        if let menuItem { menu?.removeItem(menuItem) }
        menuItem = nil
        statusButton?.image = LogoImage.menuBarTemplate()
    }

    /// Souffle quitte : voir `MeetingRecorder.closeForQuit`.
    func closeForQuit() async {
        await recorder.closeForQuit()
    }

    /// Relu à chaque ouverture du menu.
    func refreshMenu() {
        menuItem?.title = Self.recordTitle(recording: recorder.isRecording)
    }

    // MARK: - Enregistrement

    @objc private func toggleRecording() {
        if recorder.isRecording {
            recorder.stop()
        } else {
            startRecording(platform: nil)
        }
    }

    private func startRecording(platform: CallPlatform?) {
        guard !recorder.isRecording else { return }
        if Credentials.access.isReady {
            // Lancé à la main pendant un appel reconnu : la réunion porte quand même le nom du service.
            recorder.start(platform: platform ?? watcher.call?.platform)
        } else {
            openSettings() // sans compte ni clés, rien ne serait transcrit
        }
    }

    /// Les notes d'une réunion qui vient d'être enregistrée ; écrites, la carte « Compte rendu prêt » les annonce sur
    /// le bord droit, sauf si un nouvel enregistrement a commencé. Un échec se lit dans l'onglet Réunions.
    private func writeNotes(afterRecording id: UUID) async {
        await meetings.writeNotes(for: id)
        guard running, !recorder.isRecording, let record = try? await openStore().load(id),
              record.notes != nil, record.notesFailure == nil else { return }
        let detail = [MeetingLabels.duration(of: record), MeetingLabels.actions(of: record)].compactMap { $0 }.joined(separator: " · ")
        panel.notesReady(detail: detail) { [weak self] in self?.openMeeting(id) }
    }

    /// Au début d'un appel, la carte « Prendre des notes ? » ; à la fin d'un appel enregistré, l'arrêt.
    private func watchCalls() {
        panel.follow(offers: { [weak self] platform in
            self?.startRecording(platform: platform)
        }, decline: { [weak watcher] in
            watcher?.decline()
        })
        watcher.start { [weak panel, weak recorder] action in
            switch action {
            case .offer(let call): panel?.offer(call.platform)
            case .withdraw: panel?.withdrawOffer()
            case .callEnded: recorder?.callEnded()
            }
        }
    }

    // MARK: - Menu et barre des menus

    private func addMenuItem() {
        guard let menu else { return }
        let item = NSMenuItem(title: Self.recordTitle(recording: false), action: #selector(toggleRecording), keyEquivalent: "")
        item.target = self
        // Juste sous « Ouvrir Souffle ».
        menu.insertItem(item, at: 1)
        menuItem = item
    }

    /// Point rouge dans la barre des menus pendant que le son est capté ; l'onglet Réunions sait qu'on enregistre.
    private func followRecorder() {
        guard running else { return }
        withObservationTracking {
            let capturing = recorder.status == .recording || recorder.status == .reconnecting
            statusButton?.image = capturing ? LogoImage.menuBarRecording() : LogoImage.menuBarTemplate()
            let (inProgress, captured) = (recorder.meetingsInProgress, recorder.capturedID)
            // Rien de nouveau à lire sur disque quand seul l'état de la capture a bougé.
            guard inProgress != meetings.recordingIDs || captured != meetings.capturedID else { return }
            meetings.recordingIDs = inProgress
            meetings.capturedID = captured
            Task { [meetings] in await meetings.recordingChanged() }
        } onChange: { [weak self] in
            Task { @MainActor in self?.followRecorder() }
        }
    }

    private static func recordTitle(recording: Bool) -> String {
        recording ? "Arrêter l’enregistrement" : "Enregistrer une réunion"
    }
}
