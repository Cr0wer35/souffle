import Foundation
import Testing
import SouffleCore
@testable import SouffleStorage

/// Les modifications ciblées : chacune change ce qu'elle dit, refait l'index des textes, et ne touche jamais à la
/// transcription.
@Suite("SQLiteMeetingStore updates")
struct SQLiteMeetingStoreUpdateTests {
    /// `database` est gardé par le test : son dossier disparaît avec lui.
    private func stored(_ record: MeetingRecord, in database: TemporaryDatabase) async throws -> SQLiteMeetingStore {
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        try await store.save(record)
        return store
    }

    @Test func renamingChangesTheTitleAndWhatSearchFinds() async throws {
        let record = Meetings.record("Réunion", text: "le budget")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.rename(record.id, to: "Point budget printemps")
        let loaded = try #require(try await store.load(record.id))
        #expect(loaded.title == "Point budget printemps")
        #expect(loaded.segments == record.segments)
        #expect(try await store.search("printemps").map(\.id) == [record.id])
        #expect(try await store.search("reunion").isEmpty)
    }

    @Test func aNamedVoiceIsKeptAcrossSavesSearchedAndUnnamedByAnEmptyName() async throws {
        let record = Meetings.record("Point", text: "bonjour")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.nameSpeaker(0, of: record.id, as: "  Claire ")
        try await store.nameSpeaker(2, of: record.id, as: "Karim")
        #expect(try await store.load(record.id)?.speakerNames == [0: "Claire", 2: "Karim"])
        #expect(try await store.search("clai").map(\.id) == [record.id])
        // La sauvegarde finale d'un enregistrement ne porte pas de noms : ceux déjà donnés restent.
        try await store.save(record)
        #expect(try await store.load(record.id)?.speakerNames == [0: "Claire", 2: "Karim"])
        try await store.nameSpeaker(0, of: record.id, as: " ")
        #expect(try await SQLiteMeetingStore(fileURL: database.fileURL).load(record.id)?.speakerNames == [2: "Karim"])
        #expect(try await store.search("claire").isEmpty)
    }

    @Test func notesSavedThenFailedKeepTheTranscriptAndThePreviousNotes() async throws {
        let record = Meetings.record("Point", status: .transcribed, text: "on lance lundi")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        let notes = MeetingNotes(title: "Lancement", summary: "On lance lundi.", decisions: ["Lancer lundi"])
        try await store.saveNotes(notes, for: record.id)
        var loaded = try #require(try await store.load(record.id))
        #expect(loaded.notes == notes)
        #expect(loaded.status == .notesReady)
        #expect(loaded.segments == record.segments)
        #expect(try await store.search("lancement").map(\.id) == [record.id])
        try await store.saveNotesFailure("Crédit Anthropic épuisé", status: .notesReady, for: record.id)
        loaded = try #require(try await SQLiteMeetingStore(fileURL: database.fileURL).load(record.id))
        #expect(loaded.status == .notesReady)
        #expect(loaded.notesFailure == "Crédit Anthropic épuisé")
        #expect(loaded.notes == notes)
        #expect(loaded.segments == record.segments)
        // Des notes écrites effacent l'échec.
        try await store.saveNotes(notes, for: record.id)
        #expect(try await store.load(record.id)?.notesFailure == nil)
    }

    @Test func updatingAnUnknownMeetingThrowsAndWritesNothing() async throws {
        let database = try TemporaryDatabase()
        let store = try await stored(Meetings.record("Gardée"), in: database)
        let unknown = UUID()
        await #expect(throws: MeetingStoreError.notFound(unknown)) { try await store.rename(unknown, to: "x") }
        await #expect(throws: MeetingStoreError.notFound(unknown)) { try await store.nameSpeaker(0, of: unknown, as: "x") }
        await #expect(throws: MeetingStoreError.notFound(unknown)) {
            try await store.saveNotes(MeetingNotes(title: "", summary: "x"), for: unknown)
        }
        await #expect(throws: MeetingStoreError.notFound(unknown)) {
            try await store.saveNotesFailure("x", status: .notesFailed, for: unknown)
        }
        let names = try SQLiteConnection(fileURL: database.fileURL).rows("SELECT count(*) FROM speaker_names") { $0.int(0) }
        #expect(names == [0])
    }

    /// Un titre changé pendant l'enregistrement survit à l'écriture finale ; la transcription, elle, est complétée.
    @Test func finishingARecordingKeepsATitleRenamedMeanwhile() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let recording = MeetingRecord(startedAt: Date(timeIntervalSince1970: 1_765_000_000), platform: .meet,
                                      title: MeetingRecord.defaultTitle(platform: .meet), status: .recording)
        try await store.save(recording)
        try await store.rename(recording.id, to: "Point budget")

        var final = recording
        final.status = .transcribed
        final.endedAt = Date(timeIntervalSince1970: 1_765_000_600)
        final.segments = [TranscriptSegment(source: .microphone, startMs: 0, endMs: 900, text: "On valide le budget")]
        try await store.finishRecording(final)

        let saved = try #require(try await store.load(recording.id))
        #expect(saved.title == "Point budget")
        #expect(saved.status == .transcribed)
        #expect(saved.endedAt == final.endedAt)
        #expect(saved.segments == final.segments)
        #expect(try await store.search("point budget").map(\.id) == [recording.id])
        #expect(try await store.search("valide").map(\.id) == [recording.id])
    }
}
