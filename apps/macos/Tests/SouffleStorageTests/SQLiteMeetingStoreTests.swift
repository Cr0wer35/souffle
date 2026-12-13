import Foundation
import Testing
import SouffleCore
@testable import SouffleStorage

/// Réunions de test, à des instants en millisecondes entières : le format les garde exactement.
enum Meetings {
    static func record(_ title: String, hoursAgo: Double = 1, status: MeetingStatus = .transcribed, text: String = "",
                       notes: MeetingNotes? = nil) -> MeetingRecord {
        MeetingRecord(startedAt: Date(timeIntervalSince1970: 1_765_000_000 - hoursAgo * 3600), title: title, status: status,
                      segments: text.isEmpty ? [] : [TranscriptSegment(source: .system, speakerIndex: 0, startMs: 0, endMs: 1_000, text: text)],
                      notes: notes)
    }
}

@Suite("SQLiteMeetingStore")
struct SQLiteMeetingStoreTests {
    @Test func savedMeetingLoadsBackIdentical() async throws {
        let database = try TemporaryDatabase()
        let record = MeetingRecord(
            startedAt: Date(timeIntervalSince1970: 1_765_000_000.123), endedAt: Date(timeIntervalSince1970: 1_765_003_600.456),
            platform: .slackHuddle, title: "Point produit", status: .notesReady,
            segments: [TranscriptSegment(source: .microphone, startMs: 0, endMs: 1_200, text: "Bonjour à tous"),
                       TranscriptSegment(source: .system, speakerIndex: 1, startMs: 1_300, endMs: 2_000, text: "Salut"),
                       TranscriptSegment(source: .system, startMs: 2_100, endMs: 2_500, text: "Inaudible")],
            gaps: [TranscriptGap(source: .system, startMs: 3_000, endMs: 8_000),
                   TranscriptGap(source: .microphone, startMs: 9_000, endMs: 12_000, kind: .pause),
                   TranscriptGap(source: .system, startMs: 9_000, endMs: 12_000, kind: .pause)],
            notes: MeetingNotes(title: "Produit", summary: "On lance.", decisions: ["Lancer lundi"],
                                actions: [ActionItem(text: "Écrire l'annonce", owner: "Claire", due: "vendredi"), ActionItem(text: "Relire")]))
        try await SQLiteMeetingStore(fileURL: database.fileURL).save(record)
        #expect(try await SQLiteMeetingStore(fileURL: database.fileURL).load(record.id) == record)
        #expect(try await SQLiteMeetingStore(fileURL: database.fileURL).load(UUID()) == nil)
    }

    @Test func savingAgainReplacesTheWholeMeeting() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        var record = Meetings.record("Brouillon", text: "ancien passage")
        try await store.save(record)
        record.title = "Final"
        record.segments = [TranscriptSegment(source: .microphone, startMs: 0, endMs: 500, text: "nouveau")]
        record.notes = MeetingNotes(title: "Notes", summary: "Résumé")
        try await store.save(record)
        #expect(try await store.load(record.id) == record)
        #expect(try await store.list().count == 1)
        #expect(try await store.search("ancien").isEmpty)
        #expect(try await store.search("brouillon").isEmpty)
        #expect(try await store.search("resume").map(\.id) == [record.id])
    }

    @Test func listsNewestFirstWithTheCoreWordCount() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let old = Meetings.record("Ancienne", hoursAgo: 48, text: " un\n deux  trois\t", notes: MeetingNotes(title: "N", summary: "S"))
        let recent = Meetings.record("Récente", hoursAgo: 1)
        try await store.save(old)
        try await store.save(recent)
        let list = try await store.list()
        #expect(list == [MeetingSummary(recent), MeetingSummary(old)])
        #expect(list.last?.wordCount == 3)
        #expect(list.last?.hasNotes == true)
    }

    @Test func appendedSegmentsSurviveACrashAndTheMeetingBecomesInterrupted() async throws {
        let database = try TemporaryDatabase()
        let recording = Meetings.record("En cours", status: .recording)
        let first = TranscriptSegment(source: .microphone, startMs: 0, endMs: 900, text: "Bonjour")
        let second = TranscriptSegment(source: .system, speakerIndex: 0, startMs: 950, endMs: 1_800, text: "Bonjour Mathis")
        do {
            let store = try SQLiteMeetingStore(fileURL: database.fileURL)
            try await store.save(recording)
            try await store.save(Meetings.record("Finie", hoursAgo: 2))
            try await store.append([first], gaps: [], to: recording.id)
            try await store.append([second], gaps: [TranscriptGap(source: .system, startMs: 2_000, endMs: 4_000)], to: recording.id)
        }
        let reopened = try SQLiteMeetingStore(fileURL: database.fileURL)
        #expect(try await reopened.markInterruptedRecordings() == 1)
        #expect(try await reopened.markInterruptedRecordings() == 0)
        let loaded = try await reopened.load(recording.id)
        #expect(loaded?.status == .interrupted)
        #expect(loaded?.segments == [first, second])
        #expect(loaded?.gaps.count == 1)
        #expect(try await reopened.list().map(\.status) == [.interrupted, .transcribed])
    }

    @Test func appendingToAnUnknownMeetingThrowsAndWritesNothing() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let unknown = UUID()
        await #expect(throws: MeetingStoreError.notFound(unknown)) {
            try await store.append([TranscriptSegment(source: .microphone, startMs: 0, endMs: 1, text: "orphelin")], gaps: [], to: unknown)
        }
        let connection = try SQLiteConnection(fileURL: database.fileURL)
        #expect(try connection.rows("SELECT count(*) FROM segments") { $0.int(0) } == [0])
        #expect(try await store.search("orphelin").isEmpty)
    }

    @Test func searchIgnoresCaseAndAccentsInTitleTranscriptAndNotes() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let withText = Meetings.record("Point équipe", hoursAgo: 1, text: "On parle du Décret, c’est urgent")
        let withNotes = Meetings.record("Client", hoursAgo: 2, notes: MeetingNotes(title: "Devis", summary: "Relance prévue",
                                                                                  actions: [ActionItem(text: "Écrire à Claire")]))
        try await store.save(withText)
        try await store.save(withNotes)
        #expect(try await store.search("décret").map(\.id) == [withText.id])
        #expect(try await store.search("DECRET").map(\.id) == [withText.id])
        #expect(try await store.search("EQUIPE").map(\.id) == [withText.id])
        #expect(try await store.search("ECRIRE a claire").map(\.id) == [withNotes.id])
        #expect(try await store.search("ecrire a clai").map(\.id) == [withNotes.id])
        #expect(try await store.search("clai ecrire").map(\.id) == [withNotes.id])
        #expect(try await store.search("urgent decret").map(\.id) == [withText.id])
        #expect(try await store.search("decret claire").isEmpty)
        #expect(try await store.search("c'est").map(\.id) == [withText.id])
        #expect(try await store.search("  ").count == 2)
        #expect(try await store.search("absent").isEmpty)
        #expect(try await store.search("cret").isEmpty)
    }

    @Test func searchNeverReadsTheQueryAsSyntax() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        try await store.save(Meetings.record("Réunion", text: "abc-defg-hij"))
        for query in ["!!!", "\"", "a\"b", "NOT", "x OR y", "abc-defg", "(", "*", "titre:", "^a"] {
            _ = try await store.search(query)
        }
        #expect(try await store.search("abc-defg").count == 1)
    }

    @Test func unreadableNotesKeepTheListReadable() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let record = Meetings.record("Notes abîmées", notes: MeetingNotes(title: "N", summary: "S"))
        try await store.save(record)
        try SQLiteConnection(fileURL: database.fileURL).run("UPDATE meetings SET notes_json = '{\"title\": 1}'")
        #expect(try await store.list().map(\.hasNotes) == [true])
        await #expect(throws: DecodingError.self) { try await store.load(record.id) }
    }

    @Test func unknownValuesFromAnotherWriter() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let record = Meetings.record("Webex", hoursAgo: 1)
        try await store.save(record)
        let connection = try SQLiteConnection(fileURL: database.fileURL)
        try connection.run("UPDATE meetings SET platform = 'webex'")
        #expect(try await store.load(record.id)?.platform == nil)
        try connection.run("UPDATE meetings SET status = 'archived'")
        await #expect(throws: SQLiteError.invalidValue(column: "meetings.status")) { try await store.list() }
    }
}
