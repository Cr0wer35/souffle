import Foundation
import Testing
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
        for table in ["meetings", "segments", "gaps", "deleted_meetings", "segments_fts", "notes_fts"] {
            #expect(tables.contains(table))
        }
        #expect(try connection.rows("PRAGMA journal_mode") { $0.text(0) } == ["wal"])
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
        for index in ["segments_fts", "notes_fts"] {
            #expect(try reopened.rows("SELECT v FROM \(index)_config WHERE k = 'secure-delete'") { $0.int(0) } == [1])
        }
    }
}
