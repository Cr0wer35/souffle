import Foundation
import SQLite3

/// Échec côté SQLite, ou fichier que cette version de Souffle ne sait pas lire.
public enum SQLiteError: Error, Equatable {
    /// Code et message rendus par SQLite (jamais de contenu de réunion dedans : ce sont des messages de la bibliothèque).
    case failed(code: Int32, message: String)
    /// Fichier écrit par une version plus récente de Souffle : on ne touche à rien.
    case newerSchema(version: Int)
    /// Valeur inconnue de ce format dans une colonne obligatoire.
    case invalidValue(column: String)
}

/// Une valeur liée à un `?` d'une requête.
protocol SQLiteBindable {
    func bind(to statement: OpaquePointer, at index: Int32) -> Int32
}

extension Int: SQLiteBindable {
    func bind(to statement: OpaquePointer, at index: Int32) -> Int32 {
        sqlite3_bind_int64(statement, index, Int64(self))
    }
}

extension String: SQLiteBindable {
    func bind(to statement: OpaquePointer, at index: Int32) -> Int32 {
        // SQLITE_TRANSIENT : SQLite copie le texte, la chaîne Swift temporaire peut disparaître.
        sqlite3_bind_text(statement, index, self, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
}

extension Optional: SQLiteBindable where Wrapped: SQLiteBindable {
    func bind(to statement: OpaquePointer, at index: Int32) -> Int32 {
        guard let value = self else { return sqlite3_bind_null(statement, index) }
        return value.bind(to: statement, at: index)
    }
}

/// La ligne courante d'une requête, lue par numéro de colonne.
struct SQLiteRow {
    fileprivate let statement: OpaquePointer

    func int(_ column: Int32) -> Int {
        Int(sqlite3_column_int64(statement, column))
    }

    func optionalInt(_ column: Int32) -> Int? {
        sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : int(column)
    }

    func text(_ column: Int32) -> String {
        optionalText(column) ?? ""
    }

    func optionalText(_ column: Int32) -> String? {
        sqlite3_column_text(statement, column).map { String(cString: $0) }
    }
}

/// Une connexion à un fichier SQLite. Pas `Sendable` : elle appartient à un seul acteur.
final class SQLiteConnection {
    private let handle: OpaquePointer

    init(fileURL: URL) throws {
        var handle: OpaquePointer?
        let code = sqlite3_open_v2(fileURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard code == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close_v2(handle)
            throw SQLiteError.failed(code: code, message: message)
        }
        self.handle = handle
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    /// Une ou plusieurs instructions sans paramètre (schéma, pragmas).
    func execute(_ sql: String) throws {
        try check(sqlite3_exec(handle, sql, nil, nil, nil))
    }

    /// Une instruction qui ne renvoie pas de ligne.
    func run(_ sql: String, _ values: [any SQLiteBindable] = []) throws {
        try prepare(sql).run(values)
    }

    func rows<T>(_ sql: String, _ values: [any SQLiteBindable] = [], _ read: (SQLiteRow) throws -> T) throws -> [T] {
        try prepare(sql).rows(values, read)
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        var statement: OpaquePointer?
        try check(sqlite3_prepare_v2(handle, sql, -1, &statement, nil))
        return SQLiteStatement(statement!, connection: self)
    }

    /// Tout ou rien : une erreur dans `body` annule ce qu'il a écrit.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    /// Lignes touchées par la dernière instruction.
    var changes: Int {
        Int(sqlite3_changes(handle))
    }

    /// Recopie le journal WAL dans la base puis le vide : plus rien d'effacé ne reste dans le fichier `-wal`.
    func checkpointTruncate() throws {
        try check(sqlite3_wal_checkpoint_v2(handle, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil))
    }

    func check(_ code: Int32) throws {
        guard code != SQLITE_OK else { return }
        throw SQLiteError.failed(code: code, message: String(cString: sqlite3_errmsg(handle)))
    }
}

/// Une requête préparée, réutilisable : liée, exécutée, puis remise à zéro.
final class SQLiteStatement {
    private let handle: OpaquePointer
    /// Gardée en vie tant que la requête existe : une requête ne survit pas à sa connexion.
    private let connection: SQLiteConnection

    fileprivate init(_ handle: OpaquePointer, connection: SQLiteConnection) {
        self.handle = handle
        self.connection = connection
    }

    deinit {
        sqlite3_finalize(handle)
    }

    func run(_ values: [any SQLiteBindable]) throws {
        _ = try rows(values) { _ in () }
    }

    func rows<T>(_ values: [any SQLiteBindable], _ read: (SQLiteRow) throws -> T) throws -> [T] {
        defer {
            sqlite3_reset(handle)
            sqlite3_clear_bindings(handle)
        }
        for (offset, value) in values.enumerated() {
            try connection.check(value.bind(to: handle, at: Int32(offset + 1)))
        }
        var result: [T] = []
        var code = sqlite3_step(handle)
        while code == SQLITE_ROW {
            result.append(try read(SQLiteRow(statement: handle)))
            code = sqlite3_step(handle)
        }
        try connection.check(code == SQLITE_DONE ? SQLITE_OK : code)
        return result
    }
}
