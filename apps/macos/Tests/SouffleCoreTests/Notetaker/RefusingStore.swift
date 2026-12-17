import Foundation
@testable import SouffleCore

/// Un magasin qui refuse certaines écritures (la création, ou la suppression de certaines réunions) ; le reste passe
/// au magasin en mémoire.
actor RefusingStore: MeetingStore {
    struct Refused: Error {}
    private let inner: InMemoryMeetingStore
    private let refusesSave: Bool
    private let refusedDeletes: Set<UUID>

    init(_ inner: InMemoryMeetingStore = InMemoryMeetingStore(), refusingSave: Bool = false, refusingDeletes: Set<UUID> = []) {
        self.inner = inner
        self.refusesSave = refusingSave
        self.refusedDeletes = refusingDeletes
    }

    func save(_ record: MeetingRecord) async throws {
        if refusesSave { throw Refused() }
        try await inner.save(record)
    }

    func delete(_ id: UUID) async throws {
        if refusedDeletes.contains(id) { throw Refused() }
        try await inner.delete(id)
    }

    func list() async throws -> [MeetingSummary] { try await inner.list() }
    func load(_ id: UUID) async throws -> MeetingRecord? { try await inner.load(id) }
    func finishRecording(_ record: MeetingRecord) async throws { try await inner.finishRecording(record) }
    func append(_ segments: [TranscriptSegment], gaps: [TranscriptGap], to id: UUID) async throws {
        try await inner.append(segments, gaps: gaps, to: id)
    }
    func markInterruptedRecordings() async throws -> Int { try await inner.markInterruptedRecordings() }
    func search(_ query: String) async throws -> [MeetingSummary] { try await inner.search(query) }
    func deleteAll(_ ids: Set<UUID>) async throws -> Int { try await inner.deleteAll(ids) }
    func markInterrupted(_ id: UUID) async throws { try await inner.markInterrupted(id) }
    func rename(_ id: UUID, to title: String) async throws { try await inner.rename(id, to: title) }
    func nameSpeaker(_ speakerIndex: Int, of id: UUID, as name: String) async throws {
        try await inner.nameSpeaker(speakerIndex, of: id, as: name)
    }
    func saveUserNotes(_ text: String, for id: UUID) async throws { try await inner.saveUserNotes(text, for: id) }
    func saveNotes(_ notes: MeetingNotes, for id: UUID) async throws { try await inner.saveNotes(notes, for: id) }
    func setDone(_ done: Bool, action text: String, at index: Int, of id: UUID) async throws {
        try await inner.setDone(done, action: text, at: index, of: id)
    }
    func saveNotesFailure(_ reason: String, status: MeetingStatus, for id: UUID) async throws {
        try await inner.saveNotesFailure(reason, status: status, for: id)
    }
    func reports(of id: UUID) async throws -> [MeetingNotes] { try await inner.reports(of: id) }
    func questions(of id: UUID) async throws -> [MeetingExchange] { try await inner.questions(of: id) }
    func saveQuestion(_ exchange: MeetingExchange, of id: UUID) async throws { try await inner.saveQuestion(exchange, of: id) }
}
