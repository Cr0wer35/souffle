import Foundation

/// Où vivent les réunions. Aujourd'hui une base locale ; demain, peut-être, une synchronisation :
/// d'où une interface asynchrone, sans rien de propre à SQLite.
public protocol MeetingStore: Sendable {
    /// Les réunions, les plus récentes d'abord, sans leur transcription.
    func list() async throws -> [MeetingSummary]
    func load(_ id: UUID) async throws -> MeetingRecord?
    /// Crée la réunion ou la remplace entièrement.
    func save(_ record: MeetingRecord) async throws
    /// Ajoute des segments et des trous pendant l'enregistrement : un plantage ne perd que les dernières secondes.
    func append(_ segments: [TranscriptSegment], gaps: [TranscriptGap], to id: UUID) async throws
    /// Au lancement : les réunions restées « en cours » passent en « interrompue ». Renvoie leur nombre.
    func markInterruptedRecordings() async throws -> Int
    /// Réunions dont le titre, la transcription ou les notes contiennent la requête (casse et accents ignorés).
    func search(_ query: String) async throws -> [MeetingSummary]
    /// Supprime pour de bon : rien de la réunion ne doit rester lisible.
    func delete(_ id: UUID) async throws
    func deleteAll() async throws
}

public enum MeetingStoreError: Error, Equatable {
    case notFound(UUID)
}

/// Réunions en mémoire : tests et rendu des écrans.
public actor InMemoryMeetingStore: MeetingStore {
    private var records: [UUID: MeetingRecord]

    public init(_ records: [MeetingRecord] = []) {
        self.records = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
    }

    public func list() -> [MeetingSummary] {
        Self.newestFirst(records.values)
    }

    public func load(_ id: UUID) -> MeetingRecord? {
        records[id]
    }

    public func save(_ record: MeetingRecord) {
        records[record.id] = record
    }

    public func append(_ segments: [TranscriptSegment], gaps: [TranscriptGap], to id: UUID) throws {
        guard records[id] != nil else { throw MeetingStoreError.notFound(id) }
        records[id]?.segments += segments
        records[id]?.gaps += gaps
    }

    public func markInterruptedRecordings() -> Int {
        let open = records.values.filter { $0.status == .recording }.map(\.id)
        open.forEach { records[$0]?.status = .interrupted }
        return open.count
    }

    public func search(_ query: String) -> [MeetingSummary] {
        let needle = MeetingSearch.normalized(query)
        guard !needle.isEmpty else { return list() }
        return Self.newestFirst(records.values.filter { MeetingSearch.texts(of: $0).contains { MeetingSearch.normalized($0).contains(needle) } })
    }

    public func delete(_ id: UUID) {
        records[id] = nil
    }

    public func deleteAll() {
        records.removeAll()
    }

    private static func newestFirst(_ records: some Sequence<MeetingRecord>) -> [MeetingSummary] {
        records.sorted { $0.startedAt > $1.startedAt }.map(MeetingSummary.init)
    }
}

/// Règles de recherche communes aux stockages : ce qui est cherché, et comment on compare.
public enum MeetingSearch {
    /// Textes où chercher : titre, transcription, notes.
    public static func texts(of record: MeetingRecord) -> [String] {
        var texts = [record.title] + record.segments.map(\.text)
        if let notes = record.notes {
            texts += [notes.title, notes.summary] + notes.decisions + notes.actions.map(\.text)
        }
        return texts
    }

    /// Minuscules, sans accents, espaces autour retirées.
    public static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
