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
    /// Réunion dont la suppression attend une confirmation.
    var pendingDeletion: MeetingRecord?
    /// Dernière écriture refusée par le stockage, montrée sous l'en-tête.
    private(set) var writeError: String?

    /// Ouvre le stockage, ou rend celui déjà ouvert ; un échec laisse l'onglet en « illisible », réessayé à chaque
    /// lecture.
    private let openStore: () throws -> any MeetingStore

    init(openStore: @escaping () throws -> any MeetingStore) {
        self.openStore = openStore
    }

    /// Rempli tout de suite, sans attendre le stockage : pour le rendu des écrans en image.
    static func preview(_ records: [MeetingRecord]) -> MeetingsModel {
        let store = InMemoryMeetingStore(records)
        let model = MeetingsModel { store }
        model.content = .loaded(records.sorted { $0.startedAt > $1.startedAt })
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
        openedID = id
        transcriptPanelOpen = false
        transcriptQuery = ""
    }

    func backToList() {
        openedID = nil
        transcriptPanelOpen = false
    }

    /// Le compte rendu en Markdown, prêt pour un mail ou Notion.
    func copy(_ record: MeetingRecord) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(MeetingMarkdown.render(record), forType: .string)
    }

    func confirmDeletion() async {
        guard let record = pendingDeletion else { return }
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
