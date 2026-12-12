import Foundation
import Testing
@testable import SouffleCore

/// La purge supprime ce que la durée choisie rend expiré, rien d'autre, et jamais une réunion qu'on enregistre.
@Suite("Meeting retention purge")
struct MeetingRetentionTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func meeting(daysAgo: Double, status: MeetingStatus = .notesReady) -> MeetingRecord {
        MeetingRecord(startedAt: now.addingTimeInterval(-daysAgo * 86_400), title: "\(daysAgo)", status: status)
    }

    @Test func deletesExactlyTheExpiredMeetings() async throws {
        let old = meeting(daysAgo: 31)
        let interrupted = meeting(daysAgo: 400, status: .interrupted)
        let recent = meeting(daysAgo: 29)
        let recording = meeting(daysAgo: 45, status: .recording)
        let store = InMemoryMeetingStore([old, interrupted, recent, recording])
        #expect(try await RetentionPolicy(days: 30).purge(store, now: now) == PurgeResult(deleted: 2, remaining: 2))
        #expect(Set(try await store.list().map(\.id)) == [recent.id, recording.id])
    }

    /// Ce que la confirmation annonce avant de raccourcir la durée : exactement ce que la purge supprimera.
    @Test func theConfirmationCountsWhatThePurgeDeletes() async throws {
        let store = InMemoryMeetingStore([meeting(daysAgo: 100), meeting(daysAgo: 60), meeting(daysAgo: 10),
                                          meeting(daysAgo: 70, status: .recording)])
        let shorter = RetentionPolicy(days: 30)
        let announced = shorter.expired(try await store.list(), now: now).count
        #expect(announced == 2)
        #expect(try await shorter.purge(store, now: now).deleted == announced)
    }

    /// Notetaker éteint, la purge continue tant qu'il reste des réunions : les éteindre ne les garde pas pour toujours.
    @Test func purgingStopsOnlyWhenOffAndNothingIsLeft() {
        #expect(PurgeResult(deleted: 0, remaining: 0).purgeAgain(notetakerOn: true))
        #expect(PurgeResult(deleted: 1, remaining: 3).purgeAgain(notetakerOn: false))
        #expect(PurgeResult(deleted: 2, remaining: 0).purgeAgain(notetakerOn: false) == false)
    }

    /// Une suppression refusée n'arrête pas la purge : les autres partent, l'échec est compté, la réunion refusée
    /// reste et sera retentée au prochain passage, Notetaker éteint compris.
    @Test func aRefusedDeletionDoesNotStopThePurge() async throws {
        let refused = meeting(daysAgo: 50)
        let others = [meeting(daysAgo: 40), meeting(daysAgo: 60)]
        let recent = meeting(daysAgo: 5)
        let store = RefusingStore(InMemoryMeetingStore([refused, recent] + others), refusing: [refused.id])
        let result = try await RetentionPolicy(days: 30).purge(store, now: now)
        #expect(result == PurgeResult(deleted: 2, failed: 1, remaining: 2))
        #expect(Set(try await store.list().map(\.id)) == [refused.id, recent.id])
        #expect(result.purgeAgain(notetakerOn: false))
    }

    @Test func keepUntilDeletedDeletesNothing() async throws {
        let store = InMemoryMeetingStore([meeting(daysAgo: 3_000)])
        #expect(try await RetentionPolicy.keepUntilDeleted.purge(store, now: now) == PurgeResult(deleted: 0, remaining: 1))
        #expect(try await store.list().count == 1)
    }

    @Test func theChoicesAreTheDecidedOnes() {
        #expect(RetentionPolicy.choices.map(\.days) == [nil, 30, 90, 365])
    }
}

/// Un magasin dont la suppression échoue pour certaines réunions ; le reste passe au magasin en mémoire.
private actor RefusingStore: MeetingStore {
    struct Refused: Error {}
    private let inner: InMemoryMeetingStore
    private let refused: Set<UUID>

    init(_ inner: InMemoryMeetingStore, refusing refused: Set<UUID>) {
        self.inner = inner
        self.refused = refused
    }

    func delete(_ id: UUID) async throws {
        if refused.contains(id) { throw Refused() }
        try await inner.delete(id)
    }

    func list() async throws -> [MeetingSummary] { try await inner.list() }
    func load(_ id: UUID) async throws -> MeetingRecord? { try await inner.load(id) }
    func save(_ record: MeetingRecord) async throws { try await inner.save(record) }
    func finishRecording(_ record: MeetingRecord) async throws { try await inner.finishRecording(record) }
    func append(_ segments: [TranscriptSegment], gaps: [TranscriptGap], to id: UUID) async throws {
        try await inner.append(segments, gaps: gaps, to: id)
    }
    func markInterruptedRecordings() async throws -> Int { try await inner.markInterruptedRecordings() }
    func search(_ query: String) async throws -> [MeetingSummary] { try await inner.search(query) }
    func deleteAll() async throws { try await inner.deleteAll() }
    func rename(_ id: UUID, to title: String) async throws { try await inner.rename(id, to: title) }
    func nameSpeaker(_ speakerIndex: Int, of id: UUID, as name: String) async throws {
        try await inner.nameSpeaker(speakerIndex, of: id, as: name)
    }
    func saveNotes(_ notes: MeetingNotes, for id: UUID) async throws { try await inner.saveNotes(notes, for: id) }
    func saveNotesFailure(_ reason: String, status: MeetingStatus, for id: UUID) async throws {
        try await inner.saveNotesFailure(reason, status: status, for: id)
    }
}

/// La permission « son du Mac » se déduit des captures ; la dernière l'emporte.
@Suite("System audio access")
struct SystemAudioAccessTests {
    @Test func theLastCaptureWins() {
        #expect(SystemAudioAccess.notAsked.after(.soundCaptured) == .works)
        #expect(SystemAudioAccess.notAsked.after(.silentWhileAudioPlays) == .looksBlocked)
        #expect(SystemAudioAccess.looksBlocked.after(.soundCaptured) == .works)
        #expect(SystemAudioAccess.works.after(.silentWhileAudioPlays) == .looksBlocked)
    }

    @Test func rawValuesAreStable() {
        // Gardées d'un lancement à l'autre : un renommage les perdrait.
        #expect([SystemAudioAccess.notAsked, .works, .looksBlocked].map(\.rawValue) == ["not_asked", "works", "looks_blocked"])
    }
}
