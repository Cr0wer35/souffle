import Foundation
import SouffleCore

/// Nature d'un texte de réunion hors transcription, gardée dans l'index des notes pour grouper et ouvrir un résultat.
public enum MeetingTextKind: String, Sendable, CaseIterable {
    /// Titre de la réunion.
    case title
    /// Titre écrit dans les notes.
    case notesTitle = "notes_title"
    case summary
    case decision
    case action
}

/// Les réunions dans le fichier SQLite de Souffle sur ce Mac (`souffle.db`). Format décrit dans `Schema`.
/// Supprimer efface pour de bon : lignes, index de recherche, pages libérées recouvertes, journal WAL vidé.
public actor SQLiteMeetingStore: MeetingStore {
    private let connection: SQLiteConnection

    /// Ouvre le fichier (créé au besoin, avec son dossier) et l'amène à la dernière version du format.
    public init(fileURL: URL) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let connection = try SQLiteConnection(fileURL: fileURL)
        try Schema.prepare(connection)
        self.connection = connection
    }

    public func list() throws -> [MeetingSummary] {
        let words = try wordCounts()
        // Les notes ne sont pas lues : une seule mal formée ne doit pas rendre toute la liste illisible.
        let sql = "SELECT \(Self.meetingColumns), notes_json IS NOT NULL FROM meetings ORDER BY started_at_ms DESC"
        return try connection.rows(sql) { row in
            let record = try Self.meeting(row)
            return MeetingSummary(id: record.id, startedAt: record.startedAt, endedAt: record.endedAt, platform: record.platform,
                                  title: record.title, status: record.status, wordCount: words[record.id] ?? 0,
                                  hasNotes: row.int(6) == 1)
        }
    }

    public func load(_ id: UUID) throws -> MeetingRecord? {
        let key = StorageFormat.key(id)
        let sql = "SELECT \(Self.meetingColumns), notes_json FROM meetings WHERE id = ?"
        guard var record = try connection.rows(sql, [key], { row in
            var record = try Self.meeting(row)
            record.notes = try row.optionalText(6).map { try JSONDecoder().decode(MeetingNotes.self, from: Data($0.utf8)) }
            return record
        }).first else {
            return nil
        }
        record.segments = try connection.rows(
            "SELECT \(Self.segmentColumns) FROM segments WHERE meeting_id = ? ORDER BY start_ms, rowid", [key], Self.segment)
        record.gaps = try connection.rows(
            "SELECT source, start_ms, end_ms, kind FROM gaps WHERE meeting_id = ? ORDER BY start_ms, rowid", [key], Self.gap)
        return record
    }

    public func save(_ record: MeetingRecord) throws {
        let key = StorageFormat.key(record.id)
        let now = StorageFormat.milliseconds(Date())
        try connection.transaction {
            try upsertMeeting(record, at: now)
            try removeContent(of: key)
            try insert(record.segments, gaps: record.gaps, into: key, at: now)
            try indexTitleAndNotes(of: record)
        }
    }

    public func append(_ segments: [TranscriptSegment], gaps: [TranscriptGap], to id: UUID) throws {
        let key = StorageFormat.key(id)
        let now = StorageFormat.milliseconds(Date())
        try connection.transaction {
            try connection.run("UPDATE meetings SET updated_at_ms = ? WHERE id = ?", [now, key])
            guard connection.changes == 1 else { throw MeetingStoreError.notFound(id) }
            try insert(segments, gaps: gaps, into: key, at: now)
        }
    }

    public func markInterruptedRecordings() throws -> Int {
        try connection.run("UPDATE meetings SET status = ?, updated_at_ms = ? WHERE status = ?",
                           [MeetingStatus.interrupted.rawValue, StorageFormat.milliseconds(Date()), MeetingStatus.recording.rawValue])
        return connection.changes
    }

    /// Mots entiers ou débuts de mots, dans n'importe quel ordre, tous dans un même texte (un passage, le titre, un
    /// élément des notes) : « clai ecrire » trouve « Écrire à Claire ».
    /// Contrairement au stockage en mémoire, un morceau pris au milieu d'un mot (« cret ») ne trouve rien.
    public func search(_ query: String) throws -> [MeetingSummary] {
        guard !MeetingSearch.normalized(query).isEmpty else { return try list() }
        guard let match = FullTextQuery.match(query) else { return [] }
        let keys = try connection.rows("""
            SELECT meeting_id FROM segments_fts WHERE segments_fts MATCH ?1
            UNION SELECT meeting_id FROM notes_fts WHERE notes_fts MATCH ?1
            """, [match]) { $0.text(0) }
        let ids = Set(keys.compactMap(UUID.init(uuidString:)))
        return try list().filter { ids.contains($0.id) }
    }

    public func delete(_ id: UUID) throws {
        let key = StorageFormat.key(id)
        let deleted = try connection.transaction {
            try removeContent(of: key)
            try connection.run("DELETE FROM meetings WHERE id = ?", [key])
            guard connection.changes == 1 else { return false }
            try connection.run("INSERT OR REPLACE INTO deleted_meetings (id, deleted_at_ms) VALUES (?, ?)",
                               [key, StorageFormat.milliseconds(Date())])
            return true
        }
        if deleted { try connection.checkpointTruncate() }
    }

    public func deleteAll() throws {
        try connection.transaction {
            try connection.run("INSERT OR REPLACE INTO deleted_meetings (id, deleted_at_ms) SELECT id, ? FROM meetings",
                               [StorageFormat.milliseconds(Date())])
            for table in Self.contentTables + ["meetings"] {
                try connection.execute("DELETE FROM \(table)")
            }
        }
        try connection.checkpointTruncate()
    }

    // MARK: - Écriture

    /// Tables qui portent le contenu d'une réunion, par `meeting_id`.
    private static let contentTables = ["segments", "gaps", "segments_fts", "notes_fts"]

    private func upsertMeeting(_ record: MeetingRecord, at now: Int) throws {
        let notesJSON = try record.notes.map { notes in
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return String(decoding: try encoder.encode(notes), as: UTF8.self)
        }
        try connection.run("""
            INSERT INTO meetings (id, started_at_ms, ended_at_ms, platform, title, status, notes_json, notes_version, updated_at_ms)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO UPDATE SET started_at_ms = excluded.started_at_ms, ended_at_ms = excluded.ended_at_ms,
                platform = excluded.platform, title = excluded.title, status = excluded.status, notes_json = excluded.notes_json,
                notes_version = excluded.notes_version, updated_at_ms = excluded.updated_at_ms
            """, [StorageFormat.key(record.id), StorageFormat.milliseconds(record.startedAt), record.endedAt.map(StorageFormat.milliseconds),
                  record.platform?.rawValue, record.title, record.status.rawValue, notesJSON,
                  record.notes == nil ? nil : MeetingNotes.formatVersion, now])
    }

    private func removeContent(of key: String) throws {
        for table in Self.contentTables {
            try connection.run("DELETE FROM \(table) WHERE meeting_id = ?", [key])
        }
    }

    private func insert(_ segments: [TranscriptSegment], gaps: [TranscriptGap], into key: String, at now: Int) throws {
        let segmentRow = try connection.prepare("""
            INSERT INTO segments (meeting_id, source, speaker_index, start_ms, end_ms, text, updated_at_ms) VALUES (?, ?, ?, ?, ?, ?, ?)
            """)
        let segmentIndex = try connection.prepare("INSERT INTO segments_fts (meeting_id, start_ms, text) VALUES (?, ?, ?)")
        for segment in segments {
            try segmentRow.run([key, segment.source.rawValue, segment.speakerIndex, segment.startMs, segment.endMs, segment.text, now])
            try segmentIndex.run([key, segment.startMs, segment.text])
        }
        let gapRow = try connection.prepare("INSERT INTO gaps (meeting_id, source, start_ms, end_ms, kind) VALUES (?, ?, ?, ?, ?)")
        for gap in gaps {
            try gapRow.run([key, gap.source.rawValue, gap.startMs, gap.endMs, gap.kind.rawValue])
        }
    }

    /// Titre et notes, une ligne par texte avec sa nature : les mêmes textes que la recherche en mémoire
    /// (`MeetingSearch.texts`), transcription à part. La migration v2 refait le même index depuis les tables.
    private func indexTitleAndNotes(of record: MeetingRecord) throws {
        var texts: [(MeetingTextKind, String)] = [(.title, record.title)]
        if let notes = record.notes {
            texts += [(.notesTitle, notes.title), (.summary, notes.summary)]
            texts += notes.decisions.map { (.decision, $0) } + notes.actions.map { (.action, $0.text) }
        }
        let row = try connection.prepare("INSERT INTO notes_fts (meeting_id, kind, text) VALUES (?, ?, ?)")
        for (kind, text) in texts {
            try row.run([StorageFormat.key(record.id), kind.rawValue, text])
        }
    }

    // MARK: - Lecture

    private static let meetingColumns = "id, started_at_ms, ended_at_ms, platform, title, status"
    private static let segmentColumns = "source, speaker_index, start_ms, end_ms, text"

    /// Mots par réunion, comptés avec la règle du cœur pour que la liste dise la même chose que la réunion chargée.
    private func wordCounts() throws -> [UUID: Int] {
        let counted = try connection.rows("SELECT \(Self.segmentColumns), meeting_id FROM segments") { row in
            (UUID(uuidString: row.text(5)), try Self.segment(row).wordCount)
        }
        return counted.reduce(into: [:]) { counts, entry in
            guard let id = entry.0 else { return }
            counts[id, default: 0] += entry.1
        }
    }

    /// Réunion sans transcription ni notes. Une plateforme inconnue de cette version se lit comme « aucune ».
    private static func meeting(_ row: SQLiteRow) throws -> MeetingRecord {
        guard let id = UUID(uuidString: row.text(0)) else { throw SQLiteError.invalidValue(column: "meetings.id") }
        guard let status = MeetingStatus(rawValue: row.text(5)) else { throw SQLiteError.invalidValue(column: "meetings.status") }
        return MeetingRecord(id: id, startedAt: StorageFormat.date(row.int(1)), endedAt: row.optionalInt(2).map(StorageFormat.date),
                             platform: row.optionalText(3).flatMap(CallPlatform.init(rawValue:)), title: row.text(4),
                             status: status)
    }

    private static func segment(_ row: SQLiteRow) throws -> TranscriptSegment {
        TranscriptSegment(source: try source(row.text(0)), speakerIndex: row.optionalInt(1), startMs: row.int(2),
                          endMs: row.int(3), text: row.text(4))
    }

    private static func gap(_ row: SQLiteRow) throws -> TranscriptGap {
        guard let kind = TranscriptGap.Kind(rawValue: row.text(3)) else { throw SQLiteError.invalidValue(column: "gaps.kind") }
        return TranscriptGap(source: try source(row.text(0)), startMs: row.int(1), endMs: row.int(2), kind: kind)
    }

    private static func source(_ value: String) throws -> TranscriptSource {
        guard let source = TranscriptSource(rawValue: value) else { throw SQLiteError.invalidValue(column: "source") }
        return source
    }
}
