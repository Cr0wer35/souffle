import AppKit
import Foundation
import Observation
import SouffleCore
import os

/// État de l'onglet Réunions : les réunions lues dans le stockage, la recherche, le filtre, et le compte rendu
/// ouvert (pas de @State sans Xcode : l'état vit ici).
@MainActor
@Observable
final class MeetingsModel {
    enum Content: Equatable {
        case loading
        /// Le stockage n'a pas pu être lu : rien n'est montré, rien n'est effacé.
        case failed
        /// Les plus récentes d'abord.
        case loaded([MeetingRecord])
    }

    enum Filter: Hashable {
        case all
        case withActions
        case platform(CallPlatform)
    }

    /// Les réunions d'un jour, la plus récente d'abord.
    struct Day: Identifiable {
        let day: DayKey
        let meetings: [MeetingRecord]
        var id: DayKey { day }
    }

    private(set) var content: Content = .loading
    var query = ""
    var filter: Filter = .all
    var hovered: UUID?
    /// Compte rendu ouvert ; nil : la liste.
    var openedID: UUID?
    /// Fenêtre étroite : la transcription s'ouvre en panneau par-dessus le compte rendu.
    var transcriptPanelOpen = false
    var transcriptQuery = ""
    /// Passage mis en valeur dans la transcription (clic sur l'heure d'une ligne des notes), en ms.
    var highlightedMs: Int?
    /// Titre en cours de modification (nil : pas en modification).
    var titleDraft: String?
    /// Voix en cours de nommage, et le nom tapé.
    var namingVoice: Int?
    var voiceDraft = ""
    /// Réunions dont les notes s'écrivent en ce moment.
    private(set) var notesInProgress: Set<UUID> = []
    /// Réunions enregistrées ou en train de se fermer (`MeetingRecorder.meetingsInProgress`) : jusqu'à leur écriture
    /// finale, ni leur corbeille, ni « Supprimer toutes les réunions », ni l'interrupteur du Notetaker.
    var recordingIDs: Set<UUID> = []
    var isRecording: Bool { !recordingIDs.isEmpty }
    /// La réunion captée ou en pause, celle que « Arrêter » arrête ; nil dès qu'elle se ferme.
    var capturedID: UUID?
    /// Les gestes du Notetaker, posés par lui.
    @ObservationIgnored var startRecording: () -> Void = {}
    @ObservationIgnored var stopRecording: () -> Void = {}
    @ObservationIgnored private var lastRecordingClick: TimeInterval?
    /// Réunion dont la suppression attend une confirmation.
    var pendingDeletion: MeetingRecord?
    /// Dernière écriture refusée par le stockage, montrée sous l'en-tête.
    private(set) var writeError: String?

    /// Ouvre le stockage, ou rend celui déjà ouvert ; un échec laisse l'onglet en « illisible », réessayé à chaque
    /// lecture.
    private let openStore: () throws -> any MeetingStore
    private let notesWriter: (UUID) async -> Void

    init(openStore: @escaping () throws -> any MeetingStore, writeNotes: @escaping (UUID) async -> Void) {
        self.openStore = openStore
        notesWriter = writeNotes
    }

    /// Rempli tout de suite, sans attendre le stockage : pour le rendu des écrans en image, notes en cours comprises.
    static func preview(_ records: [MeetingRecord], writing: Set<UUID> = []) -> MeetingsModel {
        let store = InMemoryMeetingStore(records)
        let model = MeetingsModel(openStore: { store }, writeNotes: { _ in })
        model.content = .loaded(records.sorted { $0.startedAt > $1.startedAt })
        model.notesInProgress = writing
        return model
    }

    func reload() async {
        do {
            let store = try openStore()
            var records: [MeetingRecord] = []
            for summary in try await store.list() {
                if let record = try await store.load(summary.id) { records.append(record) }
            }
            content = .loaded(records)
        } catch {
            Log.meetings.error("Meetings list unreadable: \(error.localizedDescription, privacy: .public)")
            content = .failed
        }
    }

    /// Le bouton change de sens sous le pointeur : le second clic d'un double-clic ferait l'inverse de ce qui est demandé.
    func toggleRecording() {
        // L'instant du clic, pas celui où il est traité : ouvrir un micro lent le ferait attendre au-delà du délai.
        let click = NSApp.currentEvent?.timestamp ?? ProcessInfo.processInfo.systemUptime
        defer { lastRecordingClick = click }
        if let lastRecordingClick, click - lastRecordingClick < 0.6 { return }
        capturedID == nil ? startRecording() : stopRecording()
    }

    /// L'enregistrement commence, se ferme ou s'arrête : l'onglet, s'il a déjà été ouvert, le montre.
    func recordingChanged() async {
        if content != .loading { await reload() }
    }

    /// La transcription de la réunion ouverte, pendant qu'elle s'écrit.
    func refreshOpened() async {
        guard let openedID, let record = try? await openStore().load(openedID),
              let index = records.firstIndex(where: { $0.id == openedID }) else { return }
        var updated = records
        updated[index] = record
        content = .loaded(updated)
    }

    // MARK: - Liste

    var records: [MeetingRecord] {
        if case .loaded(let records) = content { records } else { [] }
    }

    /// Les services présents, pour les filtres : on ne propose pas un filtre qui ne trouverait rien.
    var platforms: [CallPlatform] {
        CallPlatform.allCases.filter { platform in records.contains { $0.platform == platform } }
    }

    /// Réunions retenues par la recherche (titre, transcription, notes ; sans casse ni accents) et le filtre.
    var days: [Day] {
        let needle = MeetingSearch.normalized(query)
        let kept = records.filter { record in
            matches(filter, record)
                && (needle.isEmpty || MeetingSearch.texts(of: record).contains { MeetingSearch.normalized($0).contains(needle) })
        }
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: kept) { DayKey($0.startedAt, calendar: calendar) }
        return byDay.keys.sorted(by: >).map { Day(day: $0, meetings: byDay[$0, default: []].sorted { $0.startedAt > $1.startedAt }) }
    }

    var shownCount: Int {
        days.reduce(0) { $0 + $1.meetings.count }
    }

    private func matches(_ filter: Filter, _ record: MeetingRecord) -> Bool {
        switch filter {
        case .all: true
        case .withActions: !(record.notes?.actions.isEmpty ?? true)
        case .platform(let platform): record.platform == platform
        }
    }

    // MARK: - Compte rendu

    var opened: MeetingRecord? {
        records.first { $0.id == openedID }
    }

    func open(_ id: UUID) {
        resetPage()
        openedID = id
    }

    func backToList() {
        resetPage()
        openedID = nil
    }

    /// Ce qui appartient à une page de compte rendu : rien ne passe à la suivante.
    private func resetPage() {
        transcriptPanelOpen = false
        transcriptQuery = ""
        highlightedMs = nil
        titleDraft = nil
        namingVoice = nil
    }

    /// Clic sur l'heure d'une ligne des notes : le passage est mis en valeur, la transcription s'ouvre si elle est
    /// en panneau.
    func show(passageAt milliseconds: Int) {
        transcriptQuery = ""
        highlightedMs = milliseconds
        transcriptPanelOpen = true
    }

    /// Le compte rendu en Markdown, prêt pour un mail ou Notion.
    func copy(_ record: MeetingRecord) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(MeetingMarkdown.render(record), forType: .string)
    }

    /// Ouvre un nouveau mail avec le compte rendu, dans l'app de mail de l'utilisateur.
    func email(_ record: MeetingRecord) {
        guard let service = NSSharingService(named: .composeEmail) else { return }
        service.subject = record.title
        service.perform(withItems: [MeetingMarkdown.render(record)])
    }

    func commitTitle() async {
        guard let draft = titleDraft?.trimmingCharacters(in: .whitespacesAndNewlines), let record = opened else { return }
        titleDraft = nil
        guard !draft.isEmpty, draft != record.title else { return }
        await write { try await $0.rename(record.id, to: draft) }
    }

    func startNaming(_ speakerIndex: Int, in record: MeetingRecord) {
        namingVoice = speakerIndex
        voiceDraft = record.speakerNames[speakerIndex] ?? ""
    }

    /// Le nom vaut pour toute la réunion ; vide, la voix redevient « Voix n ».
    func commitVoiceName() async {
        guard let speakerIndex = namingVoice, let record = opened else { return }
        namingVoice = nil
        let name = voiceDraft
        await write { try await $0.nameSpeaker(speakerIndex, of: record.id, as: name) }
    }

    func toggleAction(at index: Int, of record: MeetingRecord) async {
        guard var notes = record.notes, notes.actions.indices.contains(index) else { return }
        notes.actions[index].done.toggle()
        await write { try await $0.saveNotes(notes, for: record.id) }
    }

    /// Écrit (ou réécrit) le compte rendu ; une seule demande à la fois par réunion. Le résultat, notes ou raison de
    /// l'échec, est relu du stockage.
    func writeNotes(for id: UUID) async {
        guard notesInProgress.insert(id).inserted else { return }
        await notesWriter(id)
        notesInProgress.remove(id)
        await reload()
    }

    func confirmDeletion() async {
        guard let record = pendingDeletion, !recordingIDs.contains(record.id) else { return }
        pendingDeletion = nil
        if openedID == record.id { backToList() }
        await write { try await $0.delete(record.id) }
    }

    /// Écrit, puis relit tout : la liste montre toujours ce que le stockage contient.
    private func write(_ operation: (any MeetingStore) async throws -> Void) async {
        do {
            try await operation(try openStore())
            writeError = nil
        } catch {
            Log.meetings.error("Meeting write refused: \(error.localizedDescription, privacy: .public)")
            writeError = "La modification n’a pas pu être enregistrée. Rien n’a été effacé."
        }
        await reload()
    }
}
