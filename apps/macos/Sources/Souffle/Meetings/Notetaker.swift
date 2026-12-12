import AppKit
import SouffleCore

/// Le Notetaker allumé : l'onglet Réunions et l'écriture des notes, l'enregistreur, le bord droit (carte d'appel,
/// languette), la détection des appels, l'entrée du menu et la purge des réunions expirées. Créé quand le drapeau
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
    private var menuItems: [NSMenuItem] = []
    private var upkeep: Task<Void, Never>?
    private var running = true

    private static let purgeInterval: Duration = .seconds(24 * 60 * 60)

    /// `openStore` : toujours après `HistoryStore`, qui crée et migre `souffle.db` au lancement.
    init(openStore: @escaping () throws -> any MeetingStore, statusItem: NSStatusItem?,
         openSettings: @escaping () -> Void, openMeeting: @escaping (UUID) -> Void) {
        self.openStore = openStore
        self.openSettings = openSettings
        self.openMeeting = openMeeting
        statusButton = statusItem?.button
        menu = statusItem?.menu

        let writer = MeetingNotesWriter(openStore: openStore, apiKey: { Credentials.get(.anthropic) ?? "" },
                                        languageCode: { Preferences.languageCode.isEmpty ? nil : Preferences.languageCode })
        meetings = MeetingsModel(openStore: openStore, writeNotes: { await writer.write(for: $0) })
        var requestNotes: (UUID) -> Void = { _ in }
        recorder = MeetingRecorder(makeStore: openStore, makeTranscriber: {
            ScribeLiveSession(apiKey: Credentials.get(.transcription) ?? "",
                              languageCode: Preferences.languageCode.isEmpty ? nil : Preferences.languageCode,
                              keyterms: PersonalDictionary.keyterms(from: Preferences.dictionary))
        }, requestNotes: { requestNotes($0) })
        watcher = CallWatcher { [recorder] in recorder.isRecording }
        requestNotes = { [weak self] id in Task { await self?.writeNotes(afterRecording: id) } }

        panel.follow(recorder)
        watchCalls()
        addMenuItems()
        followRecorder()
        upkeep = Task { [weak self] in await self?.keepUp() }
    }

    /// Le drapeau s'éteint : plus de détection, plus de carte, plus d'entrée de menu. Les Réglages n'éteignent pas
    /// pendant un enregistrement (`MeetingsModel.isRecording`).
    func shutDown() {
        running = false
        upkeep?.cancel()
        watcher.stop()
        panel.hide()
        menuItems.forEach { menu?.removeItem($0) }
        menuItems = []
        statusButton?.image = LogoImage.menuBarTemplate()
    }

    /// Relu à chaque ouverture du menu.
    func refreshMenu() {
        menuItems.first?.title = Self.recordTitle(recording: recorder.isRecording)
    }

    /// La durée de conservation a changé : les réunions devenues trop anciennes partent tout de suite.
    func purgeExpired() async {
        do {
            let count = try await Preferences.meetingRetention.purge(try openStore(), now: Date())
            guard count > 0 else { return }
            Log.meetings.notice("\(count, privacy: .public) meetings deleted by the retention setting")
            await meetings.reload()
        } catch {
            Log.meetings.error("Retention purge failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Lancement et entretien

    /// Au démarrage : les réunions restées « en cours » ont été coupées (plantage, arrêt forcé) ; puis la purge,
    /// maintenant et toutes les 24 h.
    private func keepUp() async {
        do {
            let count = try await openStore().markInterruptedRecordings()
            if count > 0 { Log.meetings.notice("\(count, privacy: .public) recordings marked interrupted at launch") }
        } catch {
            Log.meetings.error("Meeting store unavailable at launch: \(error.localizedDescription, privacy: .public)")
        }
        while !Task.isCancelled {
            await purgeExpired()
            try? await Task.sleep(for: Self.purgeInterval)
        }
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
        if Credentials.get(.transcription)?.isEmpty == false {
            recorder.start(platform: platform)
        } else {
            openSettings() // sans clé ElevenLabs, rien ne serait transcrit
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

    private func addMenuItems() {
        guard let menu else { return }
        let item = NSMenuItem(title: Self.recordTitle(recording: false), action: #selector(toggleRecording), keyEquivalent: "")
        item.target = self
        let separator = NSMenuItem.separator()
        menu.insertItem(item, at: 2)
        menu.insertItem(separator, at: 3)
        menuItems = [item, separator]
    }

    /// Point rouge dans la barre des menus pendant que le son est capté ; l'onglet Réunions sait qu'on enregistre.
    private func followRecorder() {
        guard running else { return }
        withObservationTracking {
            let capturing = recorder.status == .recording || recorder.status == .reconnecting
            statusButton?.image = capturing ? LogoImage.menuBarRecording() : LogoImage.menuBarTemplate()
            meetings.isRecording = recorder.isRecording
        } onChange: { [weak self] in
            Task { @MainActor in self?.followRecorder() }
        }
    }

    private static func recordTitle(recording: Bool) -> String {
        recording ? "Arrêter l’enregistrement" : "Enregistrer une réunion"
    }
}
