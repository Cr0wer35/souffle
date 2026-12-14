import Foundation
import Testing
import SouffleCore
@testable import SouffleStorage

/// Dictées de test, à la seconde près : le format (millisecondes) et l'ancien JSON les gardent exactement.
enum Dictations {
    static func record(_ index: Int, text: String? = nil, heard: String? = nil, app: String? = "Notes") -> DictationRecord {
        DictationRecord(date: Date(timeIntervalSince1970: 1_765_000_000 + Double(index) * 60), appName: app,
                        words: index % 40 + 1, latencyMs: index % 3 == 0 ? nil : 400 + index, speakingMs: 2_000 + index,
                        text: text, heard: heard)
    }

    /// L'ancien `history.json`, écrit comme l'écrivait `HistoryStore` (encodeur par défaut).
    static func writeLegacy(_ records: [DictationRecord], in directory: URL) throws {
        try JSONEncoder().encode(records).write(to: directory.appendingPathComponent("history.json"))
    }
}

@Suite("SQLiteDictationStore import")
struct SQLiteDictationStoreImportTests {
    private func file(_ name: String, in database: TemporaryDatabase) -> URL {
        database.directory.appendingPathComponent(name)
    }

    private func exists(_ name: String, in database: TemporaryDatabase) -> Bool {
        FileManager.default.fileExists(atPath: file(name, in: database).path)
    }

    private func open(_ database: TemporaryDatabase) throws -> SQLiteDictationStore.Opening {
        try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: database.directory)
    }

    @Test func withoutAnOldHistoryNothingIsImported() throws {
        let database = try TemporaryDatabase()
        let opening = try open(database)
        #expect(opening.legacyImport == .nothing)
        #expect(opening.records.isEmpty)
        #expect(!exists("history.imported.json", in: database))
    }

    @Test func anEmptyOldHistoryIsImportedAndKeptAside() throws {
        let database = try TemporaryDatabase()
        try Dictations.writeLegacy([], in: database.directory)
        let opening = try open(database)
        #expect(opening.legacyImport == .imported(count: 0))
        #expect(opening.records.isEmpty)
        #expect(!exists("history.json", in: database))
        #expect(try Data(contentsOf: file("history.imported.json", in: database)) == Data("[]".utf8))
    }

    @Test func fiveHundredDictationsAreImportedOnceWithTheirTexts() async throws {
        let database = try TemporaryDatabase()
        let records = (0..<500).map { Dictations.record($0, text: $0.isMultiple(of: 2) ? "Dictée n° \($0), l’été" : nil,
                                                       app: $0 == 7 ? nil : "Notes") }
        try Dictations.writeLegacy(records, in: database.directory)
        let legacyBytes = try Data(contentsOf: file("history.json", in: database))

        let first = try open(database)
        #expect(first.legacyImport == .imported(count: 500))
        #expect(first.records == records)
        #expect(!exists("history.json", in: database))
        #expect(try Data(contentsOf: file("history.imported.json", in: database)) == legacyBytes)
        let connection = try SQLiteConnection(fileURL: database.fileURL)
        #expect(try connection.rows("SELECT count(*) FROM dictations_fts") { $0.int(0) } == [250])

        let second = try open(database)
        #expect(second.legacyImport == .nothing)
        #expect(second.records == records)
        #expect(try await second.store.records() == records)
    }

    /// Un ancien Souffle relancé réécrit un `history.json` : il est importé sans doublon, sans écraser la première copie.
    @Test func aRewrittenOldHistoryAddsOnlyWhatIsNew() throws {
        let database = try TemporaryDatabase()
        let records = (0..<3).map { Dictations.record($0, text: "texte \($0)") }
        try Dictations.writeLegacy(records, in: database.directory)
        _ = try open(database)
        let firstCopy = try Data(contentsOf: file("history.imported.json", in: database))
        let newer = Dictations.record(3, text: "nouvelle")
        try Dictations.writeLegacy(records + [newer], in: database.directory)

        let opening = try open(database)
        #expect(opening.legacyImport == .imported(count: 4))
        #expect(opening.records == records + [newer])
        #expect(try Data(contentsOf: file("history.imported.json", in: database)) == firstCopy)
        #expect(exists("history.imported-2.json", in: database))
        #expect(try SQLiteConnection(fileURL: database.fileURL).rows("SELECT count(*) FROM dictations_fts") { $0.int(0) } == [4])
    }

    /// Une dictée effacée par l'utilisateur ne revient jamais, même si l'ancien fichier qui la contenait est encore là
    /// (sa suppression a échoué) et relu au lancement suivant.
    @Test func anErasedDictationIsNeverImportedAgain() async throws {
        let database = try TemporaryDatabase()
        let records = (0..<3).map { Dictations.record($0, text: "vxerased \($0)") }
        let opening = try open(database)
        for record in records { try await opening.store.insert(record) }
        try await opening.store.deleteAll()
        try Dictations.writeLegacy(records, in: database.directory)

        let reopened = try open(database)
        #expect(reopened.records.isEmpty)
        #expect(try SQLiteConnection(fileURL: database.fileURL).rows("SELECT count(*) FROM dictations_fts") { $0.int(0) } == [0])
    }

    /// Le renommage échoue (dossier de l'ancien historique en lecture seule) : l'ouverture réussit quand même, et le
    /// fichier resté en place est relu au lancement suivant sans doublon.
    @Test func aFailedRenameAfterTheImportKeepsTheHistoryUsable() throws {
        let database = try TemporaryDatabase()
        let legacyDirectory = database.directory.appendingPathComponent("legacy")
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        let records = (0..<2).map { Dictations.record($0, text: "texte \($0)") }
        try Dictations.writeLegacy(records, in: legacyDirectory)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: legacyDirectory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyDirectory.path) }

        let first = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: legacyDirectory)
        #expect(first.legacyImport == .importedButNotSetAside(count: 2))
        #expect(first.records == records)
        let second = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: legacyDirectory)
        #expect(second.legacyImport == .importedButNotSetAside(count: 2))
        #expect(second.records == records)
        #expect(try SQLiteConnection(fileURL: database.fileURL).rows("SELECT count(*) FROM dictations_fts") { $0.int(0) } == [2])

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyDirectory.path)
        let third = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: legacyDirectory)
        #expect(third.legacyImport == .imported(count: 2))
        #expect(third.records == records)
        #expect(FileManager.default.fileExists(atPath: legacyDirectory.appendingPathComponent("history.imported.json").path))
    }

    /// Illisible et impossible à renommer (dossier en lecture seule) : la base s'ouvre quand même, rien n'est importé,
    /// et le lancement suivant réessaie seulement de le mettre de côté.
    @Test func anUnreadableOldHistoryThatCannotBeMovedKeepsTheHistoryUsable() async throws {
        let database = try TemporaryDatabase()
        let legacyDirectory = database.directory.appendingPathComponent("legacy")
        try FileManager.default.createDirectory(at: legacyDirectory, withIntermediateDirectories: true)
        let legacyFile = legacyDirectory.appendingPathComponent("history.json")
        try Data("pas du json".utf8).write(to: legacyFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: legacyDirectory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyDirectory.path) }

        let first = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: legacyDirectory)
        #expect(first.legacyImport == .unreadableButNotSetAside)
        #expect(first.records.isEmpty)
        let kept = Dictations.record(1, text: "écrite pendant la session")
        try await first.store.insert(kept)
        #expect(try Data(contentsOf: legacyFile) == Data("pas du json".utf8))

        let second = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: legacyDirectory)
        #expect(second.legacyImport == .unreadableButNotSetAside)
        #expect(second.records == [kept])

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyDirectory.path)
        let third = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: legacyDirectory)
        #expect(third.legacyImport == .unreadable)
        #expect(third.records == [kept])
        #expect(try Data(contentsOf: legacyDirectory.appendingPathComponent("history.unreadable.json")) == Data("pas du json".utf8))
    }

    @Test(arguments: ["pas du json", "", "[{\"id\": 1}]"])
    func anUnreadableOldHistoryIsKeptAsideAndNeverRetried(content: String) throws {
        let database = try TemporaryDatabase()
        try Data(content.utf8).write(to: file("history.json", in: database))
        let opening = try open(database)
        #expect(opening.legacyImport == .unreadable)
        #expect(opening.records.isEmpty)
        #expect(!exists("history.json", in: database))
        #expect(try Data(contentsOf: file("history.unreadable.json", in: database)) == Data(content.utf8))
        #expect(try open(database).legacyImport == .nothing)
        #expect(exists("history.unreadable.json", in: database))
    }

    @Test func removingTheOldFilesLeavesEverythingElse() throws {
        let database = try TemporaryDatabase()
        _ = try open(database)
        let removed = ["history.json", "history.imported.json", "history.imported-2.json", "history.unreadable.json"]
        let kept = ["progress.json", "history.imported.json.bak", "history.importedx.json"]
        for name in removed + kept { try Data("x".utf8).write(to: file(name, in: database)) }
        try LegacyHistory.removeFiles(in: database.directory)
        for name in removed { #expect(!exists(name, in: database), "\(name) still there") }
        for name in kept + ["souffle.db"] { #expect(exists(name, in: database), "\(name) removed") }
    }
}

/// Effacer ne laisse rien de lisible : ni ligne, ni index, ni octet dans la base ou son journal.
/// Marqueurs en minuscules ASCII, d'une initiale que rien d'autre n'utilise (voir les tests des réunions).
@Suite("SQLiteDictationStore erasing")
struct SQLiteDictationStoreErasingTests {
    private static let markers = ["kxdictationmark", "jxlongmark", "wxheardmark"]

    /// Une dictée courte et une assez longue pour déborder sur plusieurs pages.
    private static let secrets = [
        Dictations.record(1, text: "Code d’accès kxdictationmark", heard: "code d’accès wxheardmark"),
        Dictations.record(2, text: String(repeating: "bla ", count: 3_000) + "jxlongmark"),
    ]

    private func count(_ sql: String, in database: TemporaryDatabase) throws -> Int {
        try SQLiteConnection(fileURL: database.fileURL).rows(sql) { $0.int(0) }.first ?? 0
    }

    @Test func deletingEverythingLeavesNoTextAndOneTombstonePerDictation() async throws {
        let database = try TemporaryDatabase()
        do {
            let store = try SQLiteDictationStore(fileURL: database.fileURL)
            for record in Self.secrets + [Dictations.record(3)] { try await store.insert(record) }
            for marker in Self.markers { #expect(try database.contains(marker), "\(marker) written before the delete") }
            try await store.deleteAll()
            // Connexion encore ouverte, comme dans l'app : la base et son journal sont déjà propres.
            for marker in Self.markers { #expect(try database.contains(marker) == false, "\(marker) readable before closing") }
        }
        let store = try SQLiteDictationStore(fileURL: database.fileURL)
        #expect(try await store.records().isEmpty)
        for marker in Self.markers { #expect(try database.contains(marker) == false, "\(marker) still readable on disk") }
        #expect(try count("SELECT count(*) FROM dictations_fts", in: database) == 0)
        #expect(try count("SELECT count(*) FROM deleted_dictations", in: database) == 3)
    }

    @Test func erasingTextsKeepsTheDictationsWithoutAnyText() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteDictationStore(fileURL: database.fileURL)
        let records = Self.secrets + [Dictations.record(3)]
        for record in records { try await store.insert(record) }
        let before = try count("SELECT max(updated_at_ms) FROM dictations", in: database)
        try await Task.sleep(for: .milliseconds(5))
        try await store.eraseTexts()
        for marker in Self.markers { #expect(try database.contains(marker) == false, "\(marker) still readable on disk") }
        #expect(try await store.records() == records.map { $0.withoutText() })
        #expect(try count("SELECT count(*) FROM dictations_fts", in: database) == 0)
        #expect(try count("SELECT min(updated_at_ms) FROM dictations WHERE id <> '\(records[2].id.uuidString.lowercased())'",
                          in: database) > before)
        #expect(try count("SELECT count(*) FROM deleted_dictations", in: database) == 0)
    }

    @Test func aDictationIsWrittenOnceAndIndexedOnlyWithItsText() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteDictationStore(fileURL: database.fileURL)
        let withText = Dictations.record(1, text: "premier")
        try await store.insert(withText)
        try await store.insert(withText)
        let withoutText = Dictations.record(2)
        try await store.insert(withoutText)
        #expect(try await store.records() == [withText, withoutText])
        #expect(try count("SELECT count(*) FROM dictations_fts", in: database) == 1)
    }
}

/// Un effacement demandé par l'utilisateur ne laisse le texte d'aucune dictée dans aucun fichier du dossier :
/// ni la base, ni son journal, ni les anciennes copies JSON.
@Suite("HistoryErase")
struct HistoryEraseTests {
    private static let markers = ["vxlegacymark", "yxunreadablemark", "kxdictationmark"]

    /// Un ancien historique importé, un autre mis de côté comme illisible, une dictée ajoutée depuis.
    private func seeded(_ database: TemporaryDatabase) async throws -> SQLiteDictationStore {
        try Dictations.writeLegacy([Dictations.record(1, text: "Ancienne vxlegacymark")], in: database.directory)
        let opening = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: database.directory)
        #expect(opening.legacyImport == .imported(count: 1))
        try Data("[{\"text\": \"yxunreadablemark\"".utf8).write(to: database.directory.appendingPathComponent("history.json"))
        _ = try SQLiteDictationStore.open(fileURL: database.fileURL, legacyDirectory: database.directory)
        try await opening.store.insert(Dictations.record(2, text: "Nouvelle kxdictationmark"))
        for marker in Self.markers { #expect(try readableAnywhere(marker, in: database), "\(marker) written") }
        return opening.store
    }

    private func readableAnywhere(_ marker: String, in database: TemporaryDatabase) throws -> Bool {
        let names = try FileManager.default.contentsOfDirectory(atPath: database.directory.path)
        return try names.contains { name in
            try Data(contentsOf: database.directory.appendingPathComponent(name)).range(of: Data(marker.utf8)) != nil
        }
    }

    @Test func erasingEverythingLeavesNoTextInAnyFile() async throws {
        let database = try TemporaryDatabase()
        let store = try await seeded(database)
        try await HistoryErase.everything(in: store, legacyDirectory: database.directory)
        for marker in Self.markers { #expect(try readableAnywhere(marker, in: database) == false, "\(marker) still readable") }
        #expect(try await store.records().isEmpty)
    }

    @Test func erasingTextsLeavesNoTextInAnyFileAndKeepsTheDictations() async throws {
        let database = try TemporaryDatabase()
        let store = try await seeded(database)
        try await HistoryErase.texts(in: store, legacyDirectory: database.directory)
        for marker in Self.markers { #expect(try readableAnywhere(marker, in: database) == false, "\(marker) still readable") }
        #expect(try await store.records().map(\.text) == [nil, nil])
    }

    /// Sans base ouverte, l'effacement retire quand même les anciennes copies, puis échoue : rien ne doit annoncer
    /// un effacement qui n'a pas touché `souffle.db`.
    @Test func withoutADatabaseTheOldCopiesAreRemovedAndTheEraseFails() async throws {
        let database = try TemporaryDatabase()
        try Dictations.writeLegacy([Dictations.record(1, text: "vxlegacymark")], in: database.directory)
        await #expect(throws: HistoryErase.Failure.databaseUnavailable) {
            try await HistoryErase.everything(in: nil, legacyDirectory: database.directory)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: database.directory.path).isEmpty)
        await #expect(throws: HistoryErase.Failure.databaseUnavailable) {
            try await HistoryErase.texts(in: nil, legacyDirectory: database.directory)
        }
    }
}
