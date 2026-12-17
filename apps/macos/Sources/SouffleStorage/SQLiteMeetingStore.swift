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
    /// Question restée sans réponse, point à reprendre.
    case openQuestion = "open_question"
    /// Titre ou ligne d'une partie demandée par l'utilisateur.
    case section
    /// Nom donné à une voix.
    case speaker
    /// Ce que l'utilisateur a noté lui-même.
    case userNotes = "user_notes"
}

/// Les réunions dans le fichier SQLite de Souffle sur ce Mac (`souffle.db`). Format décrit dans `Schema`.
/// Supprimer efface pour de bon : lignes, index de recherche, pages libérées recouvertes, journal WAL vidé.
public actor SQLiteMeetingStore: MeetingStore {
    private let connection: SQLiteConnection

    /// Ouvre le fichier (créé au besoin, avec son dossier) et l'amène à la dernière version du format.
    public init(fileURL: URL) throws {
        connection = try SQLiteConnection.prepared(fileURL)
    }

    public func list() throws -> [MeetingSummary] {
        // Les notes ne sont pas lues : une seule mal formée ne doit pas rendre toute la liste illisible.
        let sql = "SELECT \(Self.meetingColumns), notes_json IS NOT NULL FROM meetings ORDER BY started_at_ms DESC"
        return try connection.rows(sql) { row in
            let record = try Self.meeting(row)
            return MeetingSummary(id: record.id, startedAt: record.startedAt, endedAt: record.endedAt, platform: record.platform,
                                  title: record.title, status: record.status, hasNotes: row.int(6) == 1)
        }
    }

    public func load(_ id: UUID) throws -> MeetingRecord? {
        let key = StorageFormat.key(id)
        let sql = "SELECT \(Self.meetingColumns), notes_json, notes_failure, user_notes FROM meetings WHERE id = ?"
        guard var record = try connection.rows(sql, [key], { row in
            var record = try Self.meeting(row)
            record.notes = try row.optionalText(6).map { try JSONDecoder().decode(MeetingNotes.self, from: Data($0.utf8)) }
            record.notesFailure = row.optionalText(7)
            record.userNotes = row.text(8)
            return record
        }).first else {
            return nil
        }
        record.segments = try connection.rows(
            "SELECT \(Self.segmentColumns) FROM segments WHERE meeting_id = ? ORDER BY start_ms, rowid", [key], Self.segment)
        record.gaps = try connection.rows(
            "SELECT source, start_ms, end_ms, kind FROM gaps WHERE meeting_id = ? ORDER BY start_ms, rowid", [key], Self.gap)
        record.speakerNames = try speakerNames(of: key)
        return record
    }

    public func save(_ record: MeetingRecord) throws {
        let key = StorageFormat.key(record.id)
        let now = StorageFormat.milliseconds(Date())
        try connection.transaction {
            try upsertMeeting(record, at: now)
            try removeContent(of: key, tables: Self.transcriptTables)
            try insert(record.segments, gaps: record.gaps, into: key, at: now)
            try reindexTexts(of: key)
        }
    }

    public func finishRecording(_ record: MeetingRecord) throws {
        let key = StorageFormat.key(record.id)
        let now = StorageFormat.milliseconds(Date())
        try connection.transaction {
            try connection.run("UPDATE meetings SET status = ?, ended_at_ms = ?, updated_at_ms = ? WHERE id = ?",
                               [record.status.rawValue, record.endedAt.map(StorageFormat.milliseconds), now, key])
            guard connection.changes == 1 else { throw MeetingStoreError.notFound(record.id) }
            try removeContent(of: key, tables: Self.transcriptTables)
            try insert(record.segments, gaps: record.gaps, into: key, at: now)
            try reindexTexts(of: key)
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
            try removeContent(of: key, tables: Self.contentTables)
            try connection.run("DELETE FROM meetings WHERE id = ?", [key])
            guard connection.changes == 1 else { return false }
            try connection.run("INSERT OR REPLACE INTO deleted_meetings (id, deleted_at_ms) VALUES (?, ?)",
                               [key, StorageFormat.milliseconds(Date())])
            return true
        }
        if deleted { try connection.checkpointTruncate() }
    }

    public func markInterrupted(_ id: UUID) throws {
        try connection.run("UPDATE meetings SET status = ?, updated_at_ms = ? WHERE id = ? AND status = ?",
                           [MeetingStatus.interrupted.rawValue, StorageFormat.milliseconds(Date()), StorageFormat.key(id),
                            MeetingStatus.recording.rawValue])
    }

    public func deleteAll(_ ids: Set<UUID>) throws -> Int {
        let now = StorageFormat.milliseconds(Date())
        let recording = MeetingStatus.recording.rawValue
        let deleted = try connection.transaction {
            var deleted = 0
            for key in ids.map(StorageFormat.key) {
                // Une réunion qu'on enregistre reste : son écriture finale l'attend.
                try connection.run("DELETE FROM meetings WHERE id = ? AND status <> ?", [key, recording])
                guard connection.changes == 1 else { continue }
                try removeContent(of: key, tables: Self.contentTables)
                try connection.run("INSERT OR REPLACE INTO deleted_meetings (id, deleted_at_ms) VALUES (?, ?)", [key, now])
                deleted += 1
            }
            return deleted
        }
        if deleted > 0 { try connection.checkpointTruncate() }
        return deleted
    }

    public func rename(_ id: UUID, to title: String) throws {
        try update(id, set: "title = ?", [title])
    }

    public func nameSpeaker(_ speakerIndex: Int, of id: UUID, as name: String) throws {
        let key = StorageFormat.key(id)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = StorageFormat.milliseconds(Date())
        try connection.transaction {
            try touch(id, at: now)
            let voice: [any SQLiteBindable] = [key, TranscriptSource.system.rawValue, speakerIndex]
            if trimmed.isEmpty {
                try connection.run("DELETE FROM speaker_names WHERE meeting_id = ? AND source = ? AND speaker_index = ?", voice)
            } else {
                try connection.run("""
                    INSERT INTO speaker_names (meeting_id, source, speaker_index, name, updated_at_ms) VALUES (?, ?, ?, ?, ?)
                    ON CONFLICT (meeting_id, source, speaker_index) DO UPDATE SET name = excluded.name, updated_at_ms = excluded.updated_at_ms
                    """, voice + [trimmed, now])
            }
            try reindexTexts(of: key)
        }
    }

    public func saveUserNotes(_ text: String, for id: UUID) throws {
        let stored = try connection.rows("SELECT user_notes FROM meetings WHERE id = ?", [StorageFormat.key(id)]) { $0.text(0) }
        guard stored != [text] else { return }
        try update(id, set: "user_notes = ?", [text])
    }

    public func saveNotes(_ notes: MeetingNotes, for id: UUID) throws {
        let json = try Self.json(notes)
        try update(id, set: "notes_json = ?, notes_version = ?, status = ?, notes_failure = NULL",
                   [json, MeetingNotes.formatVersion, MeetingStatus.notesReady.rawValue]) {
            try keep(notes, json: json, of: StorageFormat.key(id))
        }
    }

    public func setDone(_ done: Bool, action text: String, at index: Int, of id: UUID) throws {
        let key = StorageFormat.key(id)
        try connection.transaction {
            guard let stored = try connection.rows("SELECT notes_json FROM meetings WHERE id = ?", [key], { $0.optionalText(0) }).first
            else { throw MeetingStoreError.notFound(id) }
            guard var notes = try stored.map({ try JSONDecoder().decode(MeetingNotes.self, from: Data($0.utf8)) }),
                  notes.setDone(done, action: text, at: index) else { return }
            let json = try Self.json(notes)
            // Les mots ne changent pas : l'index de recherche non plus.
            try connection.run("UPDATE meetings SET notes_json = ?, notes_version = ?, updated_at_ms = ? WHERE id = ?",
                               [json, MeetingNotes.formatVersion, StorageFormat.milliseconds(Date()), key])
            try keep(notes, json: json, of: key)
        }
    }

    public func reports(of id: UUID) throws -> [MeetingNotes] {
        try connection.rows("SELECT notes_json FROM meeting_reports WHERE meeting_id = ? ORDER BY updated_at_ms, rowid",
                            [StorageFormat.key(id)]) { try JSONDecoder().decode(MeetingNotes.self, from: Data($0.text(0).utf8)) }
    }

    public func saveNotesFailure(_ reason: String, status: MeetingStatus, for id: UUID) throws {
        try update(id, set: "notes_failure = ?, status = ?", [reason, status.rawValue])
    }

    // MARK: - Questions

    public func questions(of id: UUID) throws -> [MeetingExchange] {
        try connection.rows("SELECT id, asked_at_ms, question, answer, is_cut FROM meeting_questions WHERE meeting_id = ? ORDER BY asked_at_ms, rowid",
                            [StorageFormat.key(id)]) { row in
            guard let id = UUID(uuidString: row.text(0)) else { throw SQLiteError.invalidValue(column: "meeting_questions.id") }
            return MeetingExchange(id: id, askedAt: StorageFormat.date(row.int(1)), question: row.text(2), answer: row.text(3),
                                   isCut: row.int(4) == 1)
        }
    }

    public func saveQuestion(_ exchange: MeetingExchange, of id: UUID) throws {
        let now = StorageFormat.milliseconds(Date())
        try connection.transaction {
            try touch(id, at: now)
            try connection.run("""
                INSERT INTO meeting_questions (id, meeting_id, asked_at_ms, question, answer, is_cut, updated_at_ms) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET answer = excluded.answer, is_cut = excluded.is_cut, updated_at_ms = excluded.updated_at_ms
                """, [StorageFormat.key(exchange.id), StorageFormat.key(id), StorageFormat.milliseconds(exchange.askedAt),
                      exchange.question, exchange.answer, exchange.isCut ? 1 : 0, now])
        }
    }

    // MARK: - Écriture

    /// Tables qui portent la transcription d'une réunion et son index, réécrites par `save`.
    private static let transcriptTables = ["segments", "gaps", "segments_fts", "notes_fts"]
    /// Tout le contenu d'une réunion, par `meeting_id` : ce que la suppression efface.
    private static let contentTables = transcriptTables + ["speaker_names", "meeting_questions", "meeting_reports"]

    /// Change des colonnes de la réunion et ce que `also` écrit avec elles, puis refait l'index de ses textes.
    private func update(_ id: UUID, set assignments: String, _ values: [any SQLiteBindable], also: () throws -> Void = {}) throws {
        let key = StorageFormat.key(id)
        try connection.transaction {
            try connection.run("UPDATE meetings SET \(assignments), updated_at_ms = ? WHERE id = ?",
                               values + [StorageFormat.milliseconds(Date()), key])
            guard connection.changes == 1 else { throw MeetingStoreError.notFound(id) }
            try also()
            try reindexTexts(of: key)
        }
    }

    private func keep(_ notes: MeetingNotes, json: String, of key: String) throws {
        try connection.run("""
            INSERT INTO meeting_reports (meeting_id, style, instructions, notes_json, notes_version, updated_at_ms) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (meeting_id, style, instructions) DO UPDATE SET notes_json = excluded.notes_json,
                notes_version = excluded.notes_version, updated_at_ms = excluded.updated_at_ms
            """, [key, notes.recipe.style.rawValue, notes.recipe.instructions, json, MeetingNotes.formatVersion,
                  StorageFormat.milliseconds(Date())])
    }

    private func touch(_ id: UUID, at now: Int) throws {
        try connection.run("UPDATE meetings SET updated_at_ms = ? WHERE id = ?", [now, StorageFormat.key(id)])
        guard connection.changes == 1 else { throw MeetingStoreError.notFound(id) }
    }

    private static func json(_ notes: MeetingNotes) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(notes), as: UTF8.self)
    }

    private func upsertMeeting(_ record: MeetingRecord, at now: Int) throws {
        let notesJSON = try record.notes.map(Self.json)
        try connection.run("""
            INSERT INTO meetings (id, started_at_ms, ended_at_ms, platform, title, status, notes_json, notes_version,
                notes_failure, updated_at_ms)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO UPDATE SET started_at_ms = excluded.started_at_ms, ended_at_ms = excluded.ended_at_ms,
                platform = excluded.platform, title = excluded.title, status = excluded.status, notes_json = excluded.notes_json,
                notes_version = excluded.notes_version, notes_failure = excluded.notes_failure, updated_at_ms = excluded.updated_at_ms
            """, [StorageFormat.key(record.id), StorageFormat.milliseconds(record.startedAt), record.endedAt.map(StorageFormat.milliseconds),
                  record.platform?.rawValue, record.title, record.status.rawValue, notesJSON,
                  record.notes == nil ? nil : MeetingNotes.formatVersion, record.notesFailure, now])
        if let notes = record.notes, let notesJSON { try keep(notes, json: notesJSON, of: StorageFormat.key(record.id)) }
    }

    private func removeContent(of key: String, tables: [String]) throws {
        for table in tables {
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

    /// Titre, notes, noms des voix et notes de l'utilisateur, une ligne par texte avec sa nature, relus dans la base : les mêmes textes que
    /// la recherche en mémoire (`MeetingSearch.texts`), transcription à part. La migration v2 refait le même index
    /// depuis les tables.
    private func reindexTexts(of key: String) throws {
        try connection.run("DELETE FROM notes_fts WHERE meeting_id = ?", [key])
        guard let (title, notesJSON, userNotes) = try connection.rows("SELECT title, notes_json, user_notes FROM meetings WHERE id = ?", [key], {
            ($0.text(0), $0.optionalText(1), $0.text(2))
        }).first else { return }
        var texts: [(MeetingTextKind, String)] = [(.title, title)]
        if let notes = try notesJSON.map({ try JSONDecoder().decode(MeetingNotes.self, from: Data($0.utf8)) }) {
            texts += [(.notesTitle, notes.title), (.summary, notes.summary)]
            texts += notes.decisions.map { (.decision, $0.text) } + notes.actions.map { (.action, $0.text) }
            texts += notes.openQuestions.map { (.openQuestion, $0.text) }
            texts += notes.sections.flatMap { [$0.title] + $0.points.map(\.text) }.map { (.section, $0) }
        }
        texts += try speakerNames(of: key).sorted { $0.key < $1.key }.map { (.speaker, $0.value) }
        if !userNotes.isEmpty { texts.append((.userNotes, RichNotes.plainText(userNotes))) }
        let row = try connection.prepare("INSERT INTO notes_fts (meeting_id, kind, text) VALUES (?, ?, ?)")
        for (kind, text) in texts {
            try row.run([key, kind.rawValue, text])
        }
    }

    private func speakerNames(of key: String) throws -> [Int: String] {
        let names = try connection.rows("SELECT speaker_index, name FROM speaker_names WHERE meeting_id = ? AND source = ?",
                                        [key, TranscriptSource.system.rawValue]) { ($0.int(0), $0.text(1)) }
        return Dictionary(names, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Lecture

    private static let meetingColumns = "id, started_at_ms, ended_at_ms, platform, title, status"
    private static let segmentColumns = "source, speaker_index, start_ms, end_ms, text"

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
