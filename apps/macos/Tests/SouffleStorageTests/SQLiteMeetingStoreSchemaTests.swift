import Foundation
import Testing
import SouffleCore
@testable import SouffleStorage

@Suite("SQLiteMeetingStore schema")
struct SQLiteMeetingStoreSchemaTests {
    private func userVersion(_ connection: SQLiteConnection) throws -> Int {
        try connection.rows("PRAGMA user_version") { $0.int(0) }.first ?? 0
    }

    @Test func freshFileReachesTheLatestVersionWithEveryTable() throws {
        let database = try TemporaryDatabase()
        let connection = try SQLiteConnection(fileURL: database.fileURL)
        try Schema.prepare(connection)
        #expect(try userVersion(connection) == Schema.migrations.count)
        let tables = try connection.rows("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name") { $0.text(0) }
        for table in ["meetings", "segments", "gaps", "deleted_meetings", "segments_fts", "notes_fts",
                      "dictations", "deleted_dictations", "dictations_fts", "speaker_names", "meeting_questions",
                      "meeting_reports"] {
            #expect(tables.contains(table), "\(table) missing")
        }
        #expect(try connection.rows("PRAGMA journal_mode") { $0.text(0) } == ["wal"])
        #expect(try connection.rows("PRAGMA busy_timeout") { $0.int(0) } == [5_000])
    }

    @Test func reopeningRunsNothingAndKeepsTheRows() throws {
        let database = try TemporaryDatabase()
        let first = try SQLiteConnection(fileURL: database.fileURL)
        try Schema.prepare(first)
        try first.run("INSERT INTO deleted_meetings (id, deleted_at_ms) VALUES (?, ?)", ["x", 1])
        let second = try SQLiteConnection(fileURL: database.fileURL)
        try Schema.prepare(second)
        #expect(try userVersion(second) == Schema.migrations.count)
        #expect(try second.rows("SELECT count(*) FROM deleted_meetings") { $0.int(0) } == [1])
    }

    /// Un fichier d'une version plus ancienne, ouvert par plusieurs connexions à la fois (la recherche, les dictées,
    /// les réunions) : une seule migre, les autres attendent et le trouvent à jour, jamais « table already exists ».
    /// Un fichier neuf, lui, n'est ouvert que par l'historique au lancement : SQLite ne sait pas faire attendre deux
    /// connexions qui le passent en WAL en même temps.
    @Test func concurrentOpeningsMigrateOnce() throws {
        for _ in 0..<20 {
            let database = try TemporaryDatabase()
            do {
                let version1 = try SQLiteConnection(fileURL: database.fileURL)
                try version1.execute("PRAGMA journal_mode = WAL")
                try version1.execute(Schema.migrations[0])
                try version1.execute("PRAGMA user_version = 1")
            }
            let failures = Failures()
            DispatchQueue.concurrentPerform(iterations: 6) { _ in
                do {
                    try Schema.prepare(SQLiteConnection(fileURL: database.fileURL))
                } catch {
                    failures.append(error)
                }
            }
            #expect(failures.all.isEmpty, "\(failures.all)")
            #expect(try userVersion(SQLiteConnection(fileURL: database.fileURL)) == Schema.migrations.count)
        }
    }

    @Test func dictationsWrittenBeforeHeardExistedAreKept() throws {
        let database = try TemporaryDatabase()
        let connection = try SQLiteConnection(fileURL: database.fileURL)
        for sql in Schema.migrations.prefix(6) { try connection.execute(sql) }
        try connection.execute("PRAGMA user_version = 6")
        try connection.run("INSERT INTO dictations (id, created_at_ms, words, text, updated_at_ms) VALUES (?, 1, 2, ?, 1)",
                           ["6f9619ff-8b86-d011-b42d-00c04fc964ff", "Bonjour Claire"])
        try Schema.prepare(connection)
        let kept = try connection.rows("SELECT text, heard FROM dictations") { [$0.text(0), $0.optionalText(1)] }
        #expect(kept == [["Bonjour Claire", nil]])
    }

    @Test func fileFromANewerVersionIsLeftUntouched() throws {
        let database = try TemporaryDatabase()
        let connection = try SQLiteConnection(fileURL: database.fileURL)
        try connection.execute("PRAGMA user_version = 99")
        #expect(throws: SQLiteError.newerSchema(version: 99)) { try Schema.prepare(connection) }
        #expect(try connection.rows("SELECT count(*) FROM sqlite_master") { $0.int(0) } == [0])
    }

    @Test func deletedContentIsOverwrittenOnEveryConnection() throws {
        let database = try TemporaryDatabase()
        try Schema.prepare(SQLiteConnection(fileURL: database.fileURL))
        let reopened = try SQLiteConnection(fileURL: database.fileURL)
        try Schema.prepare(reopened)
        #expect(try reopened.rows("PRAGMA secure_delete") { $0.int(0) } == [1])
        for index in ["segments_fts", "notes_fts", "dictations_fts"] {
            #expect(try reopened.rows("SELECT v FROM \(index)_config WHERE k = 'secure-delete'") { $0.int(0) } == [1])
        }
    }

    /// Un fichier v1 (réunions seules) : la v2 refait les index des réunions depuis les tables, avec la position des
    /// passages et la nature des textes, exactement comme le magasin les écrit pour une réunion enregistrée en v2.
    @Test func version2RebuildsTheMeetingIndexesLikeTheStoreWritesThem() async throws {
        let database = try TemporaryDatabase()
        let notes = MeetingNotes(title: "Produit", summary: "On lance l’été", decisions: ["Lancer lundi", "Prix fixé"],
                                 actions: [ActionItem(text: "Écrire l'annonce", owner: "Claire"), ActionItem(text: "Relire")])
        let record = MeetingRecord(
            startedAt: Date(timeIntervalSince1970: 1_765_000_000), title: "Point produit", status: .notesReady,
            segments: [TranscriptSegment(source: .microphone, startMs: 0, endMs: 1_200, text: "Bonjour à tous"),
                       TranscriptSegment(source: .system, speakerIndex: 1, startMs: 4_500, endMs: 6_000, text: "Le budget")],
            notes: notes)
        let damagedID = UUID()
        do {
            let version1 = try SQLiteConnection(fileURL: database.fileURL)
            try version1.execute(Schema.migrations[0])
            try version1.execute("PRAGMA user_version = 1")
            // Les notes telles qu'un fichier v1 les contient : format 1, décisions en simples chaînes.
            let notesJSON = #"{"actions":[{"owner":"Claire","text":"Écrire l'annonce"},{"text":"Relire"}],"decisions":["Lancer lundi","Prix fixé"],"summary":"On lance l’été","title":"Produit"}"#
            let key = record.id.uuidString.lowercased()
            try version1.run("""
                INSERT INTO meetings (id, started_at_ms, title, status, notes_json, notes_version, updated_at_ms)
                VALUES (?, 1765000000000, 'Point produit', 'notes_ready', ?, 1, 1), (?, 1765000000000, 'Abîmée', 'notes_ready', '{"title": ', 1, 1)
                """, [key, notesJSON, damagedID.uuidString.lowercased()])
            for segment in record.segments {
                try version1.run("""
                    INSERT INTO segments (meeting_id, source, speaker_index, start_ms, end_ms, text, updated_at_ms)
                    VALUES (?, ?, ?, ?, ?, ?, 1)
                    """, [key, segment.source.rawValue, segment.speakerIndex, segment.startMs, segment.endMs, segment.text])
            }
        }
        let migrated = try SQLiteConnection(fileURL: database.fileURL)
        try Schema.prepare(migrated)
        #expect(try userVersion(migrated) == Schema.migrations.count)
        let passages = try migrated.rows("SELECT start_ms, text FROM segments_fts WHERE segments_fts MATCH 'budget'") { "\($0.int(0)) \($0.text(1))" }
        #expect(passages == ["4500 Le budget"])
        #expect(try indexedNotes(of: damagedID, in: migrated) == ["title Abîmée"])

        let fresh = try TemporaryDatabase()
        try await SQLiteMeetingStore(fileURL: fresh.fileURL).save(record)
        let written = try indexedNotes(of: record.id, in: SQLiteConnection(fileURL: fresh.fileURL))
        #expect(written == ["title Point produit", "notes_title Produit", "summary On lance l’été", "decision Lancer lundi",
                            "decision Prix fixé", "action Écrire l'annonce", "action Relire"])
        #expect(try indexedNotes(of: record.id, in: migrated) == written)
        // Les mêmes textes que la recherche en mémoire, transcription à part.
        var withoutTranscript = record
        withoutTranscript.segments = []
        #expect(written.map { String($0.drop { $0 != " " }.dropFirst()) } == MeetingSearch.texts(of: withoutTranscript))
        #expect(try await SQLiteMeetingStore(fileURL: database.fileURL).search("ete").map(\.id) == [record.id])
    }

    /// Un fichier v2 : ses trous datent d'avant la pause, la v3 les lit comme des pertes de connexion.
    @Test func version3ReadsEarlierGapsAsLostConnections() async throws {
        let database = try TemporaryDatabase()
        let id = UUID()
        do {
            let version2 = try SQLiteConnection(fileURL: database.fileURL)
            for migration in Schema.migrations.prefix(2) { try version2.execute(migration) }
            try version2.execute("PRAGMA user_version = 2")
            let key = id.uuidString.lowercased()
            try version2.run("""
                INSERT INTO meetings (id, started_at_ms, title, status, updated_at_ms) VALUES (?, 1765000000000, 'Point', 'transcribed', 1)
                """, [key])
            try version2.run("INSERT INTO gaps (meeting_id, source, start_ms, end_ms) VALUES (?, 'system', 3000, 8000)", [key])
        }
        let loaded = try await SQLiteMeetingStore(fileURL: database.fileURL).load(id)
        #expect(loaded?.gaps == [TranscriptGap(source: .system, startMs: 3_000, endMs: 8_000, kind: .connection)])
        #expect(try userVersion(SQLiteConnection(fileURL: database.fileURL)) == Schema.migrations.count)
    }

    /// Un fichier v3 : la v4 ajoute la table des noms, vide, et la raison d'un échec de notes, nulle ; ses réunions
    /// se lisent sans nom de voix ni raison.
    @Test func version4AddsSpeakerNamesEmpty() async throws {
        let database = try TemporaryDatabase()
        let id = UUID()
        do {
            let version3 = try SQLiteConnection(fileURL: database.fileURL)
            for migration in Schema.migrations.prefix(3) { try version3.execute(migration) }
            try version3.execute("PRAGMA user_version = 3")
            try version3.run("""
                INSERT INTO meetings (id, started_at_ms, title, status, updated_at_ms) VALUES (?, 1765000000000, 'Point', 'transcribed', 1)
                """, [id.uuidString.lowercased()])
        }
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        #expect(try await store.load(id)?.speakerNames == [:])
        #expect(try await store.load(id)?.notesFailure == nil)
        try await store.saveNotesFailure("Connexion impossible", status: .notesFailed, for: id)
        #expect(try await store.load(id)?.notesFailure == "Connexion impossible")
        try await store.nameSpeaker(1, of: id, as: "Claire")
        #expect(try await store.load(id)?.speakerNames == [1: "Claire"])
        #expect(try userVersion(SQLiteConnection(fileURL: database.fileURL)) == Schema.migrations.count)
    }

    /// Un fichier v4, tel que Mathis l'a : la v5 ajoute ses notes, vides, et ne touche à rien d'autre.
    @Test func version5AddsEmptyUserNotesAndKeepsEveryRow() async throws {
        let database = try TemporaryDatabase()
        let id = UUID(), key = id.uuidString.lowercased()
        do {
            let version4 = try SQLiteConnection(fileURL: database.fileURL)
            for migration in Schema.migrations.prefix(4) { try version4.execute(migration) }
            try version4.execute("PRAGMA user_version = 4")
            try version4.run("""
                INSERT INTO meetings (id, started_at_ms, title, status, notes_json, notes_version, notes_failure, updated_at_ms)
                VALUES (?, 1765000000000, 'Point', 'notes_ready', '{"title":"Produit","summary":"On lance","decisions":[],"actions":[]}', 2, 'Hors ligne', 1)
                """, [key])
            try version4.run("INSERT INTO notes_fts (meeting_id, kind, text) VALUES (?, 'title', 'Point')", [key])
            try version4.run("""
                INSERT INTO segments (meeting_id, source, speaker_index, start_ms, end_ms, text, updated_at_ms)
                VALUES (?, 'system', 0, 0, 900, 'Bonjour', 1)
                """, [key])
            try version4.run("INSERT INTO speaker_names (meeting_id, source, speaker_index, name, updated_at_ms) VALUES (?, 'system', 0, 'Claire', 1)", [key])
        }
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let loaded = try #require(try await store.load(id))
        #expect(loaded.userNotes == "")
        #expect(loaded.title == "Point")
        #expect(loaded.status == .notesReady)
        #expect(loaded.notes?.summary == "On lance")
        #expect(loaded.notesFailure == "Hors ligne")
        #expect(loaded.segments.map(\.text) == ["Bonjour"])
        #expect(loaded.speakerNames == [0: "Claire"])
        #expect(try await store.search("point").map(\.id) == [id])
        #expect(try userVersion(SQLiteConnection(fileURL: database.fileURL)) == Schema.migrations.count)
    }

    /// Un fichier v5, tel que Mathis l'a : la v6 ajoute les questions, sans aucune, garde le compte rendu écrit
    /// comme premier de ses versions, et ne touche à rien d'autre.
    @Test func version6AddsQuestionsAndKeepsEveryRow() async throws {
        let database = try TemporaryDatabase()
        let id = UUID(), key = id.uuidString.lowercased()
        do {
            let version5 = try SQLiteConnection(fileURL: database.fileURL)
            for migration in Schema.migrations.prefix(5) { try version5.execute(migration) }
            try version5.execute("PRAGMA user_version = 5")
            try version5.run("""
                INSERT INTO meetings (id, started_at_ms, title, status, notes_json, notes_version, user_notes, updated_at_ms)
                VALUES (?, 1765000000000, 'Point', 'notes_ready', '{"title":"Produit","summary":"On lance","decisions":[],"actions":[]}', 3, 'devis ok', 1)
                """, [key])
            try version5.run("INSERT INTO notes_fts (meeting_id, kind, text) VALUES (?, 'title', 'Point')", [key])
            try version5.run("""
                INSERT INTO segments (meeting_id, source, speaker_index, start_ms, end_ms, text, updated_at_ms)
                VALUES (?, 'system', 0, 0, 900, 'Bonjour', 1)
                """, [key])
        }
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let loaded = try #require(try await store.load(id))
        #expect(loaded.title == "Point")
        #expect(loaded.notes?.summary == "On lance")
        #expect(loaded.userNotes == "devis ok")
        #expect(loaded.segments.map(\.text) == ["Bonjour"])
        #expect(try await store.search("point").map(\.id) == [id])
        #expect(try await store.questions(of: id).isEmpty)
        #expect(try await store.reports(of: id) == [try #require(loaded.notes)])
        #expect(try userVersion(SQLiteConnection(fileURL: database.fileURL)) == Schema.migrations.count)
    }

    private func indexedNotes(of id: UUID, in connection: SQLiteConnection) throws -> [String] {
        try connection.rows("SELECT kind, text FROM notes_fts WHERE meeting_id = ? ORDER BY rowid", [id.uuidString.lowercased()]) {
            "\($0.text(0)) \($0.text(1))"
        }
    }
}

/// Erreurs recueillies depuis plusieurs fils.
private final class Failures: @unchecked Sendable {
    private let lock = NSLock()
    private var errors: [any Error] = []

    func append(_ error: any Error) {
        lock.withLock { errors.append(error) }
    }

    var all: [any Error] {
        lock.withLock { errors }
    }
}
