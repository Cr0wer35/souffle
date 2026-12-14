import Foundation
import Testing
@testable import SouffleCore

@Suite("MeetingStore")
struct MeetingStoreTests {
    private func meeting(_ title: String, hoursAgo: Double, status: MeetingStatus = .transcribed,
                         text: String = "", notes: MeetingNotes? = nil) -> MeetingRecord {
        MeetingRecord(startedAt: Date(timeIntervalSince1970: 1_000_000 - hoursAgo * 3600), title: title, status: status,
                      segments: text.isEmpty ? [] : [TranscriptSegment(source: .system, speakerIndex: 0, startMs: 0, endMs: 1_000, text: text)],
                      notes: notes)
    }

    @Test func listsNewestFirstWithoutTranscript() async throws {
        let old = meeting("Ancienne", hoursAgo: 48, text: "un deux trois")
        let recent = meeting("Récente", hoursAgo: 1)
        let store = InMemoryMeetingStore([old, recent])
        let list = try await store.list()
        #expect(list.map(\.title) == ["Récente", "Ancienne"])
        #expect(list.last?.wordCount == 3)
        #expect(list.last?.hasNotes == false)
    }

    @Test func appendsDuringTheRecording() async throws {
        let store = InMemoryMeetingStore()
        let record = meeting("En cours", hoursAgo: 0, status: .recording)
        try await store.save(record)
        let segment = TranscriptSegment(source: .microphone, startMs: 0, endMs: 900, text: "Bonjour")
        try await store.append([segment], gaps: [TranscriptGap(source: .system, startMs: 0, endMs: 5_000)], to: record.id)
        let loaded = try await store.load(record.id)
        #expect(loaded?.segments == [segment])
        #expect(loaded?.gaps.count == 1)
        await #expect(throws: MeetingStoreError.notFound(UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)) {
            try await store.append([segment], gaps: [], to: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)
        }
    }

    @Test func recordingsLeftOpenBecomeInterrupted() async throws {
        let store = InMemoryMeetingStore([meeting("Plantée", hoursAgo: 2, status: .recording), meeting("Finie", hoursAgo: 3)])
        #expect(try await store.markInterruptedRecordings() == 1)
        #expect(try await store.list().map(\.status) == [.interrupted, .transcribed])
        #expect(try await store.markInterruptedRecordings() == 0)
    }

    @Test func searchIgnoresCaseAndAccentsInTranscriptAndNotes() async throws {
        let withText = meeting("Point équipe", hoursAgo: 1, text: "On parle du Décret")
        let withNotes = meeting("Client", hoursAgo: 2, notes: MeetingNotes(title: "Devis", summary: "Relance prévue", actions: [ActionItem(text: "Écrire à Claire")]))
        let store = InMemoryMeetingStore([withText, withNotes])
        #expect(try await store.search("decret").map(\.id) == [withText.id])
        #expect(try await store.search("ECRIRE a claire").map(\.id) == [withNotes.id])
        #expect(try await store.search("EQUIPE").map(\.id) == [withText.id])
        #expect(try await store.search("  ").count == 2)
        #expect(try await store.search("absent").isEmpty)
    }

    @Test func userNotesAreKeptBySavesAndSearched() async throws {
        let record = meeting("Point", hoursAgo: 1, status: .recording)
        let store = InMemoryMeetingStore([record])
        try await store.saveUserNotes("Budget validé", for: record.id)
        try await store.save(record)
        try await store.finishRecording(record)
        #expect(try await store.load(record.id)?.userNotes == "Budget validé")
        #expect(try await store.search("budget").map(\.id) == [record.id])
        await #expect(throws: MeetingStoreError.notFound(UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)) {
            try await store.saveUserNotes("x", for: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)
        }
    }

    /// Les notes d'avant et les textes tapés au clavier ont des ' ; le reste de Souffle écrit ’.
    @Test func searchTellsNoApostropheApart() async throws {
        let store = InMemoryMeetingStore([meeting("Point d’équipe", hoursAgo: 1), meeting("Point d'étape", hoursAgo: 2)])
        #expect(try await store.search("d'equipe").count == 1)
        #expect(try await store.search("d’etape").count == 1)
    }

    @Test func finishingNeverRecreatesNorRenames() async throws {
        var recording = meeting("Défaut", hoursAgo: 1)
        recording.status = .recording
        let store = InMemoryMeetingStore([recording])
        try await store.rename(recording.id, to: "Renommée")
        var final = recording
        final.status = .transcribed
        try await store.finishRecording(final)
        #expect(try await store.load(recording.id)?.title == "Renommée")
        #expect(try await store.load(recording.id)?.status == .transcribed)

        try await store.delete(recording.id)
        await #expect(throws: MeetingStoreError.notFound(recording.id)) { try await store.finishRecording(final) }
        #expect(try await store.list().isEmpty)
    }

    @Test func deleteRemovesOneAndDeleteAllRemovesEverything() async throws {
        let first = meeting("A", hoursAgo: 1)
        let store = InMemoryMeetingStore([first, meeting("B", hoursAgo: 2)])
        try await store.delete(first.id)
        #expect(try await store.load(first.id) == nil)
        #expect(try await store.list().count == 1)
        try await store.deleteAll(Set(try await store.list().map(\.id)))
        #expect(try await store.list().isEmpty)
    }

    @Test func deleteAllSparesARecordingInProgress() async throws {
        let recording = meeting("En cours", hoursAgo: 0, status: .recording)
        let finished = meeting("Finie", hoursAgo: 2)
        let store = InMemoryMeetingStore([recording, finished])
        #expect(try await store.deleteAll([recording.id, finished.id]) == 1)
        #expect(try await store.list().map(\.id) == [recording.id])
    }

    /// Ce qui est effacé est ce qui a été compté : une réunion terminée après la confirmation reste.
    @Test func deleteAllErasesOnlyTheCountedMeetings() async throws {
        let counted = [meeting("A", hoursAgo: 3), meeting("B", hoursAgo: 2)]
        let endedSince = meeting("Finie depuis", hoursAgo: 1)
        let store = InMemoryMeetingStore(counted + [endedSince])
        #expect(try await store.deleteAll(Set(counted.map(\.id))) == 2)
        #expect(try await store.list().map(\.id) == [endedSince.id])
    }

    @Test func aFailedFinalWriteMarksOnlyThatRecordingInterrupted() async throws {
        let failed = meeting("Ratée", hoursAgo: 1, status: .recording)
        let other = meeting("En cours", hoursAgo: 0, status: .recording)
        let done = meeting("Finie", hoursAgo: 2, status: .notesReady)
        let store = InMemoryMeetingStore([failed, other, done])
        try await store.markInterrupted(failed.id)
        try await store.markInterrupted(done.id)
        #expect(try await store.load(failed.id)?.status == .interrupted)
        #expect(try await store.load(other.id)?.status == .recording)
        #expect(try await store.load(done.id)?.status == .notesReady)
    }
}

@Suite("RetentionPolicy")
struct RetentionPolicyTests {
    private let now = Date(timeIntervalSince1970: 10_000_000)

    private func summary(daysAgo: Double, status: MeetingStatus = .notesReady) -> MeetingSummary {
        MeetingSummary(MeetingRecord(startedAt: now.addingTimeInterval(-daysAgo * 86_400), title: "R", status: status))
    }

    @Test func keepUntilDeletedExpiresNothing() {
        #expect(RetentionPolicy.keepUntilDeleted.expired([summary(daysAgo: 4_000)], now: now).isEmpty)
    }

    @Test func expiresMeetingsOlderThanTheLimit() {
        let old = summary(daysAgo: 31)
        let recent = summary(daysAgo: 29)
        #expect(RetentionPolicy(days: 30).expired([old, recent], now: now) == [old.id])
    }

    @Test func neverExpiresARecordingInProgress() {
        #expect(RetentionPolicy(days: 1).expired([summary(daysAgo: 5, status: .recording)], now: now).isEmpty)
    }
}

/// Les mêmes règles que le stockage SQLite pour les modifications ciblées.
@Suite("InMemoryMeetingStore updates")
struct InMemoryMeetingStoreUpdateTests {
    private let record = MeetingRecord(startedAt: Date(timeIntervalSince1970: 0), title: "Point", status: .transcribed,
                                       segments: [TranscriptSegment(source: .system, speakerIndex: 0, startMs: 0, endMs: 1, text: "bonjour")])

    @Test func namesSurviveSavesAndAreSearched() async throws {
        let store = InMemoryMeetingStore([record])
        try await store.nameSpeaker(0, of: record.id, as: " Claire ")
        try await store.save(record)
        #expect(try await store.load(record.id)?.speakerNames == [0: "Claire"])
        #expect(try await store.search("claire").map(\.id) == [record.id])
        try await store.nameSpeaker(0, of: record.id, as: "")
        #expect(try await store.load(record.id)?.speakerNames == [:])
    }

    @Test func notesRenameAndFailure() async throws {
        let store = InMemoryMeetingStore([record])
        let notes = MeetingNotes(title: "T", summary: "S")
        try await store.saveNotes(notes, for: record.id)
        try await store.rename(record.id, to: "Nouveau")
        try await store.saveNotesFailure("Connexion impossible", status: .notesFailed, for: record.id)
        let loaded = try #require(try await store.load(record.id))
        #expect(loaded.title == "Nouveau")
        #expect(loaded.notes == notes)
        #expect(loaded.status == .notesFailed)
        #expect(loaded.notesFailure == "Connexion impossible")
        try await store.saveNotes(notes, for: record.id)
        #expect(try await store.load(record.id)?.notesFailure == nil)
        await #expect(throws: MeetingStoreError.notFound(record.id)) { try await InMemoryMeetingStore().rename(record.id, to: "x") }
    }
}
