import AppKit
import SouffleCore

/// Le Notetaker allumé : l'onglet Réunions et l'écriture des notes, l'enregistreur, le bord de l'écran (carte d'appel,
/// languette), la détection des appels et les lignes du menu. Créé quand le drapeau s'allume ; `shutDown()` arrête tout quand il s'éteint, et les réunions enregistrées restent.
///
/// Rien ne capte ni ne demande de permission avant le premier enregistrement.
@MainActor
final class Notetaker {
    let meetings: MeetingsModel
    private let recorder: MeetingRecorder
    private let panel = RecordingPanel()
    private let callWindow: CallWindow
    private let watcher: CallWatcher
    private let openStore: () throws -> any MeetingStore
    private let openSettings: () -> Void
    private let openMeeting: (UUID) -> Void
    private weak var statusButton: NSStatusBarButton?
    private let menu: RecordingMenu
    private var running = true

    /// `openStore` : toujours après `HistoryStore`, qui crée et migre `souffle.db` au lancement.
    /// `userNotes` : les notes tapées survivent au Notetaker, tant que le disque ne les a pas prises.
    /// `recordingClosed` : une réunion enregistrée vient d'être fermée (les réunions gardées ont changé).
    init(openStore: @escaping () throws -> any MeetingStore, userNotes: UserNoteDrafts, statusItem: NSStatusItem?,
         openSettings: @escaping () -> Void, openMeeting: @escaping (UUID) -> Void,
         recordingClosed: @escaping () -> Void) {
        self.openStore = openStore
        self.openSettings = openSettings
        self.openMeeting = openMeeting
        statusButton = statusItem?.button

        let writer = MeetingNotesWriter(openStore: openStore, userNotes: userNotes.text(of:), access: { Credentials.access },
                                        languageCode: { Preferences.languageCode.isEmpty ? nil : Preferences.languageCode })
        let answerer = MeetingAnswerer { Credentials.access }
        meetings = MeetingsModel(openStore: openStore, userNotes: userNotes, writeNotes: { await writer.write(for: $0, recipe: $1, show: $2) },
                                 answer: answerer.answer)
        var requestNotes: (UUID) -> Void = { _ in }
        recorder = MeetingRecorder(makeStore: openStore, makeTranscriber: {
            ScribeLiveSession(connector: ScribeConnector(access: Credentials.access),
                              languageCode: Preferences.languageCode.isEmpty ? nil : Preferences.languageCode,
                              keyterms: PersonalDictionary.keyterms(from: Preferences.dictionary))
        }, keepNotes: { userNotes.type($0, for: $1) },
           requestNotes: { requestNotes($0) }, closed: recordingClosed)
        callWindow = CallWindow(tab: panel.model) { [meetings] in meetings.conversation(of: $0.id) }
        watcher = CallWatcher { [recorder] in recorder.isRecording }
        recorder.isInCall = { [weak watcher] in watcher?.call != nil }
        menu = RecordingMenu(menu: statusItem?.menu, recorder: recorder)
        requestNotes = { [weak self] id in
            let awake = StayAwake("Writing meeting notes")
            Task {
                defer { awake.end() }
                await self?.writeNotes(afterRecording: id)
            }
        }

        meetings.liveCall = { [recorder] in recorder.call }
        meetings.startRecording = { [weak self] in self?.startRecording(platform: nil) }
        meetings.stopRecording = { [recorder] in recorder.stop() }
        meetings.openCallWindow = { [weak self] in self?.openCallWindow() }
        menu.onStart = { [weak self] in self?.startRecording(platform: nil) }
        menu.onOpenWindow = { [weak self] in self?.openCallWindow() }
        panel.model.onOpenWindow = { [weak self] in self?.openCallWindow() }
        panel.follow(recorder)
        watchCalls()
        followRecorder()
    }

    /// Le drapeau s'éteint : plus de détection, plus de carte, plus d'entrée de menu. Les Réglages n'éteignent pas
    /// pendant un enregistrement ni sa fermeture (`MeetingsModel.isRecording`).
    func shutDown() {
        running = false
        watcher.stop()
        panel.hide()
        callWindow.close(unless: nil)
        menu.remove()
        Task { [meetings] in await meetings.userNotes.flush() }
        statusButton?.image = LogoImage.menuBarTemplate()
    }

    /// Souffle quitte : voir `MeetingRecorder.closeForQuit`.
    func closeForQuit() async {
        await recorder.closeForQuit()
    }

    var isRecording: Bool { recorder.isRecording }

    /// Une dictée n'est pas dite à la réunion : elle n'entre pas dans sa transcription.
    func setDictating(_ dictating: Bool) {
        recorder.setDictating(dictating)
    }

    /// Relu à chaque ouverture du menu.
    func refreshMenu() {
        menu.refresh()
    }

    /// Réglages › Réunions.
    func setTabSize(_ size: RecordingTabSize) {
        panel.model.size = size
    }

    // MARK: - Enregistrement

    private func openCallWindow() {
        if let call = recorder.call { callWindow.show(call) }
    }

    private func startRecording(platform: CallPlatform?) {
        guard !recorder.isRecording else { return }
        if Credentials.access.isReady {
            // Lancé à la main pendant un appel reconnu : la réunion porte quand même le nom du service.
            recorder.start(platform: platform ?? watcher.call?.platform)
        } else {
            openSettings() // sans compte, rien ne serait transcrit
        }
    }

    /// Les notes d'une réunion qui vient d'être enregistrée ; écrites, la carte « Compte rendu prêt » les annonce sur
    /// le bord de l'écran, sauf si un nouvel enregistrement a commencé. Un échec se lit dans l'onglet Réunions.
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

    // MARK: - Barre des menus

    /// Point rouge dans la barre des menus pendant que le son est capté ; l'onglet Réunions sait qu'on enregistre.
    private func followRecorder() {
        guard running else { return }
        withObservationTracking {
            let capturing = recorder.status == .recording || recorder.status == .reconnecting
            statusButton?.image = capturing ? LogoImage.menuBarRecording() : LogoImage.menuBarTemplate()
            let (inProgress, captured) = (recorder.meetingsInProgress, recorder.capturedID)
            callWindow.close(unless: captured)
            // Rien de nouveau à lire sur disque quand seul l'état de la capture a bougé.
            guard inProgress != meetings.inProgress || captured != meetings.capturedID else { return }
            meetings.recordingChanged(inProgress: inProgress, captured: captured)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followRecorder() }
        }
    }
}
