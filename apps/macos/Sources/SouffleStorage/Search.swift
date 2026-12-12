import Foundation
import SouffleCore

/// Où ouvrir un résultat.
public enum SearchTarget: Hashable, Sendable {
    case dictation(UUID)
    /// Un passage de la transcription, par son début.
    case meetingPassage(meetingID: UUID, startMs: Int)
    /// Un texte de la réunion hors transcription : son titre, ou un élément de ses notes.
    case meetingText(meetingID: UUID, kind: MeetingTextKind)
}

/// Quelques mots autour de ce qui a été trouvé, tels qu'écrits (accents compris), découpés en morceaux surlignés ou non.
public struct SearchExcerpt: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public let text: String
        public let isHighlighted: Bool

        public init(_ text: String, isHighlighted: Bool = false) {
            self.text = text
            self.isHighlighted = isHighlighted
        }
    }

    public let parts: [Part]

    public var text: String {
        parts.map(\.text).joined()
    }

    public init(parts: [Part]) {
        self.parts = parts
    }
}

public struct SearchHit: Equatable, Sendable {
    public let target: SearchTarget
    public let excerpt: SearchExcerpt

    public init(target: SearchTarget, excerpt: SearchExcerpt) {
        self.target = target
        self.excerpt = excerpt
    }
}

/// Résultats groupés par nature ; dans chaque groupe, le plus pertinent d'abord (`bm25`). Deux index différents ne
/// donnent pas des scores comparables : les groupes ne se mélangent pas.
public struct SearchResults: Equatable, Sendable {
    public var dictations: [SearchHit] = []
    /// Réunions trouvées par leur titre, puis passages de transcription.
    public var meetings: [SearchHit] = []
    /// Notes des réunions : titre des notes, résumé, décisions, actions.
    public var notes: [SearchHit] = []

    public var isEmpty: Bool {
        dictations.isEmpty && meetings.isEmpty && notes.isEmpty
    }

    public init(dictations: [SearchHit] = [], meetings: [SearchHit] = [], notes: [SearchHit] = []) {
        self.dictations = dictations
        self.meetings = meetings
        self.notes = notes
    }
}

/// La recherche de la palette dans `souffle.db` : dictées et réunions, sur les index plein texte. Lecture seule,
/// sur sa propre connexion. Même saisie que la recherche des réunions (`FullTextQuery`) : chaque mot, en début de mot,
/// dans n'importe quel ordre, sans casse ni accents, tous dans un même texte ; jamais lue comme syntaxe FTS5.
public actor SouffleSearch {
    private let connection: SQLiteConnection

    /// Ouvre le fichier (créé au besoin, avec son dossier) et l'amène à la dernière version du format.
    public init(fileURL: URL) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let connection = try SQLiteConnection(fileURL: fileURL)
        try Schema.prepare(connection)
        self.connection = connection
    }

    /// Au plus `limit` résultats par groupe. Saisie vide ou sans aucun mot : aucun résultat.
    public func search(_ query: String, limit: Int = 20) throws -> SearchResults {
        guard let match = FullTextQuery.match(query) else { return SearchResults() }
        var results = SearchResults()
        results.dictations = try hits("dictations_fts", textColumn: 1, match: match, limit: limit, columns: "dictation_id") { row in
            .dictation(try Self.id(row.text(0)))
        }
        let titles = try meetingTexts(match: match, limit: limit, filter: "kind = '\(MeetingTextKind.title.rawValue)'")
        let passages = try hits("segments_fts", textColumn: 2, match: match, limit: limit, columns: "meeting_id, start_ms") { row in
            .meetingPassage(meetingID: try Self.id(row.text(0)), startMs: row.int(1))
        }
        results.meetings = Array((titles + passages).prefix(limit))
        results.notes = try meetingTexts(match: match, limit: limit, filter: "kind <> '\(MeetingTextKind.title.rawValue)'")
        return results
    }

    // MARK: - Requêtes

    /// Textes de réunion hors transcription, parmi ceux que `filter` retient par leur nature.
    private func meetingTexts(match: String, limit: Int, filter: String) throws -> [SearchHit] {
        try hits("notes_fts", textColumn: 2, match: match, limit: limit, columns: "meeting_id, kind", filter: filter) { row in
            guard let kind = MeetingTextKind(rawValue: row.text(1)) else { throw SQLiteError.invalidValue(column: "notes_fts.kind") }
            return .meetingText(meetingID: try Self.id(row.text(0)), kind: kind)
        }
    }

    /// Les lignes d'un index qui contiennent chaque mot, les plus pertinentes d'abord, avec leur extrait. `columns` sont
    /// lues par `target` à partir de la colonne 0 ; l'extrait vient après.
    private func hits(_ index: String, textColumn: Int, match: String, limit: Int, columns: String, filter: String? = nil,
                      target: (SQLiteRow) throws -> SearchTarget) throws -> [SearchHit] {
        let excerptColumn = Int32(columns.split(separator: ",").count)
        let sql = """
            SELECT \(columns), snippet(\(index), \(textColumn), char(2), char(3), '…', \(Self.excerptWords))
            FROM \(index) WHERE \(index) MATCH ?\(filter.map { " AND \($0)" } ?? "")
            ORDER BY bm25(\(index)) LIMIT ?
            """
        return try connection.rows(sql, [match, limit]) { row in
            SearchHit(target: try target(row), excerpt: Self.excerpt(row.text(excerptColumn)))
        }
    }

    // MARK: - Format

    /// Mots par extrait : une ligne de palette.
    private static let excerptWords = 12

    /// `snippet()` encadre chaque mot trouvé de STX (2) et ETX (3), caractères qu'aucune dictée ne contient.
    static func excerpt(_ marked: String) -> SearchExcerpt {
        var parts: [SearchExcerpt.Part] = []
        var current = ""
        var highlighted = false
        for character in marked {
            guard character == "\u{2}" || character == "\u{3}" else {
                current.append(character)
                continue
            }
            if !current.isEmpty { parts.append(SearchExcerpt.Part(current, isHighlighted: highlighted)) }
            current = ""
            highlighted = character == "\u{2}"
        }
        if !current.isEmpty { parts.append(SearchExcerpt.Part(current, isHighlighted: highlighted)) }
        return SearchExcerpt(parts: parts)
    }

    private static func id(_ key: String) throws -> UUID {
        guard let id = UUID(uuidString: key) else { throw SQLiteError.invalidValue(column: "id") }
        return id
    }
}
