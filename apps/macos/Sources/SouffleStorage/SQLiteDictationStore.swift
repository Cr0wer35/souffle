import Foundation
import SouffleCore

/// Les dictées dans le fichier SQLite de Souffle (`souffle.db`), toutes gardées jusqu'à ce que l'utilisateur les
/// efface. Format décrit dans `Schema`. Effacer efface pour de bon : lignes, index, pages libérées recouvertes,
/// journal WAL vidé.
public actor SQLiteDictationStore {
    /// Le magasin ouvert au lancement, avec ce qu'il contient déjà.
    public struct Opening: Sendable {
        public let store: SQLiteDictationStore
        /// Toutes les dictées, de la plus ancienne à la plus récente.
        public let records: [DictationRecord]
        public let legacyImport: LegacyHistory.Import
    }

    private let connection: SQLiteConnection

    /// Ouvre le fichier (créé au besoin, avec son dossier) et l'amène à la dernière version du format.
    public init(fileURL: URL) throws {
        self.init(connection: try SQLiteConnection.prepared(fileURL))
    }

    private init(connection: SQLiteConnection) {
        self.connection = connection
    }

    /// Au lancement, sur le fil de l'appelant : ouvre le fichier, importe une fois l'ancien `history.json` de
    /// `legacyDirectory`, puis lit toutes les dictées. Synchrone, pour qui doit les avoir avant de continuer.
    public static func open(fileURL: URL, legacyDirectory: URL) throws -> Opening {
        let connection = try SQLiteConnection.prepared(fileURL)
        let legacyImport = try LegacyHistory.importOnce(from: legacyDirectory) { records in
            try connection.transaction {
                for record in records { try insert(record, into: connection) }
            }
        }
        let records = try readAll(connection)
        return Opening(store: SQLiteDictationStore(connection: connection), records: records, legacyImport: legacyImport)
    }

    public func records() throws -> [DictationRecord] {
        try Self.readAll(connection)
    }

    /// Ajoute une dictée. Une dictée déjà présente (même identifiant) n'est pas réécrite.
    public func insert(_ record: DictationRecord) throws {
        try connection.transaction { try Self.insert(record, into: connection) }
    }

    /// Retire le texte de chaque dictée (le reste est gardé) et de l'index ; rien ne reste lisible sur le disque.
    public func eraseTexts() throws {
        try connection.transaction {
            try connection.run("UPDATE dictations SET text = NULL, heard = NULL, updated_at_ms = ? WHERE text IS NOT NULL",
                               [StorageFormat.milliseconds(Date())])
            try connection.execute("DELETE FROM dictations_fts")
        }
        try connection.checkpointTruncate()
    }

    /// Efface toutes les dictées ; chacune laisse une pierre tombale sans contenu, pour une future synchronisation.
    public func deleteAll() throws {
        try connection.transaction {
            try connection.run("INSERT OR REPLACE INTO deleted_dictations (id, deleted_at_ms) SELECT id, ? FROM dictations",
                               [StorageFormat.milliseconds(Date())])
            try connection.execute("DELETE FROM dictations_fts")
            try connection.execute("DELETE FROM dictations")
        }
        try connection.checkpointTruncate()
    }

    // MARK: - Format

    /// Une dictée sans texte n'a pas de ligne dans l'index. Une dictée effacée (`deleted_dictations`) n'est jamais
    /// réécrite, même relue d'un ancien fichier qui n'a pas pu être supprimé.
    private static func insert(_ record: DictationRecord, into connection: SQLiteConnection) throws {
        let key = StorageFormat.key(record.id)
        try connection.run("""
            INSERT OR IGNORE INTO dictations (id, created_at_ms, app_name, words, latency_ms, speaking_ms, text, heard, updated_at_ms)
            SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?
            WHERE NOT EXISTS (SELECT 1 FROM deleted_dictations WHERE id = ?1)
            """, [key, StorageFormat.milliseconds(record.date), record.appName, record.words, record.latencyMs,
                  record.speakingMs, record.text, record.heard, StorageFormat.milliseconds(Date())])
        guard connection.changes == 1, let text = record.text else { return }
        try connection.run("INSERT INTO dictations_fts (dictation_id, text) VALUES (?, ?)", [key, text])
    }

    private static func readAll(_ connection: SQLiteConnection) throws -> [DictationRecord] {
        try connection.rows("""
            SELECT id, created_at_ms, app_name, words, latency_ms, speaking_ms, text, heard FROM dictations
            ORDER BY created_at_ms, rowid
            """) { row in
            guard let id = UUID(uuidString: row.text(0)) else { throw SQLiteError.invalidValue(column: "dictations.id") }
            return DictationRecord(id: id, date: StorageFormat.date(row.int(1)), appName: row.optionalText(2), words: row.int(3),
                                   latencyMs: row.optionalInt(4), speakingMs: row.optionalInt(5), text: row.optionalText(6), heard: row.optionalText(7))
        }
    }
}

/// Un effacement demandé par l'utilisateur : la base et les anciennes copies JSON, qui gardent les textes en clair.
/// Les anciennes copies sont retirées même si la base échoue ou n'a pas pu s'ouvrir (`store` nul) ; la première
/// erreur est rendue ensuite. Sans base, l'effacement échoue toujours : `souffle.db` n'a pas été touché.
public enum HistoryErase {
    public enum Failure: Error, Equatable {
        /// `souffle.db` n'a pas pu s'ouvrir au lancement : ses dictées sont toujours sur le disque.
        case databaseUnavailable
    }

    /// Effacer l'historique, ou le désactiver.
    public static func everything(in store: SQLiteDictationStore?, legacyDirectory: URL) async throws {
        try await both({ try await required(store).deleteAll() }, legacyDirectory: legacyDirectory)
    }

    /// Ne plus garder le texte des dictées.
    public static func texts(in store: SQLiteDictationStore?, legacyDirectory: URL) async throws {
        try await both({ try await required(store).eraseTexts() }, legacyDirectory: legacyDirectory)
    }

    private static func required(_ store: SQLiteDictationStore?) throws -> SQLiteDictationStore {
        guard let store else { throw Failure.databaseUnavailable }
        return store
    }

    private static func both(_ database: () async throws -> Void, legacyDirectory: URL) async throws {
        var failure: (any Error)?
        do { try await database() } catch { failure = error }
        do { try LegacyHistory.removeFiles(in: legacyDirectory) } catch { failure = failure ?? error }
        if let failure { throw failure }
    }
}

/// L'ancien historique, `history.json` (les 500 dernières dictées, avant SQLite). Importé une seule fois puis
/// renommé ; jamais supprimé automatiquement : seul un effacement demandé par l'utilisateur le retire.
public enum LegacyHistory {
    /// Ce que l'import a trouvé.
    public enum Import: Equatable, Sendable {
        /// Pas de `history.json` : déjà importé, ou jamais d'historique.
        case nothing
        /// Dictées lues et écrites dans la base ; le fichier est devenu `history.imported.json`.
        case imported(count: Int)
        /// Dictées écrites dans la base, mais `history.json` n'a pas pu être renommé : il reste en place et sera relu
        /// au prochain lancement, sans doublon (une dictée déjà présente n'est pas réécrite).
        case importedButNotSetAside(count: Int)
        /// Fichier illisible (non lu ou non décodé) : renommé `history.unreadable.json`, rien importé, jamais réessayé.
        case unreadable
        /// Fichier illisible qui n'a pas pu être renommé : laissé en place, rien importé. Le lancement suivant le trouve
        /// toujours illisible et réessaie seulement de le mettre de côté.
        case unreadableButNotSetAside
    }

    static let sourceName = "history.json"
    static let importedName = "history.imported"
    static let unreadableName = "history.unreadable"

    /// Lit `history.json`, passe ses dictées à `write` (qui les écrit d'un bloc), puis renomme le fichier. Si
    /// l'écriture échoue, le fichier reste en place et l'import sera refait au prochain lancement.
    static func importOnce(from directory: URL, write: ([DictationRecord]) throws -> Void) throws -> Import {
        let source = directory.appendingPathComponent(sourceName)
        guard FileManager.default.fileExists(atPath: source.path) else { return .nothing }
        // Illisible, qu'il ne s'ouvre pas ou ne se décode pas : mis de côté tel quel.
        guard let data = try? Data(contentsOf: source),
              let records = try? JSONDecoder().decode([DictationRecord].self, from: data) else {
            do {
                try moveAside(source, as: unreadableName, in: directory)
            } catch {
                // Rien n'est importé de toute façon : la base doit s'ouvrir, l'historique de la session en dépend.
                return .unreadableButNotSetAside
            }
            return .unreadable
        }
        try write(records)
        do {
            try moveAside(source, as: importedName, in: directory)
        } catch {
            // Les dictées sont déjà dans la base : un renommage raté ne doit pas priver la session de son historique.
            return .importedButNotSetAside(count: records.count)
        }
        return .imported(count: records.count)
    }

    /// Retire `history.json` et ses copies mises de côté. Seulement sur un effacement demandé par l'utilisateur :
    /// elles gardent en clair les textes des dictées d'avant SQLite.
    public static func removeFiles(in directory: URL) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        for name in names where name == sourceName || isSetAside(name) {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// `history.imported.json`, ou `history.imported-2.json` si le premier existe déjà (un ancien Souffle relancé
    /// a réécrit un `history.json`) : une copie mise de côté n'en écrase jamais une autre.
    private static func moveAside(_ source: URL, as baseName: String, in directory: URL) throws {
        var destination = directory.appendingPathComponent(baseName + ".json")
        var attempt = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = directory.appendingPathComponent("\(baseName)-\(attempt).json")
            attempt += 1
        }
        try FileManager.default.moveItem(at: source, to: destination)
    }

    private static func isSetAside(_ name: String) -> Bool {
        [importedName, unreadableName].contains { name == $0 + ".json" || (name.hasPrefix($0 + "-") && name.hasSuffix(".json")) }
    }
}
