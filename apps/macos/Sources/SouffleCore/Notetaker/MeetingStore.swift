import Foundation

/// Où vivent les réunions. Aujourd'hui une base locale ; demain, peut-être, une synchronisation :
/// d'où une interface asynchrone, sans rien de propre à SQLite.
public protocol MeetingStore: Sendable {
    /// Les réunions, les plus récentes d'abord, sans leur transcription.
    func list() async throws -> [MeetingSummary]
    func load(_ id: UUID) async throws -> MeetingRecord?
    /// Crée la réunion ou la remplace entièrement, sauf ce que l'utilisateur y a mis : les noms des voix et ses
    /// propres notes ne changent que par `nameSpeaker` et `saveUserNotes`.
    func save(_ record: MeetingRecord) async throws
    /// Fin d'un enregistrement : statut, fin et transcription complète. La réunion doit encore exister (supprimée
    /// pendant l'enregistrement ou sa fermeture : `notFound`, rien n'est recréé) ; ni son titre, que l'utilisateur a pu
    /// changer pendant l'enregistrement, ni ses notes (les siennes et celles de Claude), ni les noms des
    /// voix ne changent.
    func finishRecording(_ record: MeetingRecord) async throws
    /// Ajoute des segments et des trous pendant l'enregistrement : un plantage ne perd que les dernières secondes.
    func append(_ segments: [TranscriptSegment], gaps: [TranscriptGap], to id: UUID) async throws
    /// Au lancement : les réunions restées « en cours » passent en « interrompue ». Renvoie leur nombre.
    func markInterruptedRecordings() async throws -> Int
    /// L'écriture finale d'un enregistrement a échoué : la réunion, encore « en cours », passe en « interrompue » tout
    /// de suite (comptée, purgeable, supprimable). Sans effet sur une réunion terminée.
    func markInterrupted(_ id: UUID) async throws
    /// Réunions dont le titre, la transcription ou les notes contiennent la requête (casse et accents ignorés).
    func search(_ query: String) async throws -> [MeetingSummary]
    /// Supprime pour de bon : rien de la réunion ne doit rester lisible.
    func delete(_ id: UUID) async throws
    /// « Supprimer toutes les réunions » : exactement celles comptées dans la confirmation (`ids`), jamais une réunion
    /// qu'on enregistre (statut `recording`), même si l'interface se trompe. Renvoie le nombre supprimé.
    @discardableResult
    func deleteAll(_ ids: Set<UUID>) async throws -> Int

    // Modifications ciblées : chacune ne réécrit que ce qu'elle change, jamais la transcription.
    func rename(_ id: UUID, to title: String) async throws
    /// Nomme une voix du son du Mac pour toute la réunion ; un nom vide la renomme « Voix n ».
    func nameSpeaker(_ speakerIndex: Int, of id: UUID, as name: String) async throws
    /// Les notes de l'utilisateur, en entier. Jamais une création (`notFound`) ; rien n'est écrit si rien n'a changé.
    func saveUserNotes(_ text: String, for id: UUID) async throws
    /// Notes écrites : ce sont celles qu'on montre, et la réunion passe en « compte
    /// rendu prêt », sans échec. Celles d'une autre recette restent dans `reports(of:)`.
    func saveNotes(_ notes: MeetingNotes, for id: UUID) async throws
    /// Coche ou décoche une seule action du compte rendu gardé, relu au moment d'écrire : celui qu'on montre a pu vieillir.
    /// `index` est sa place à l'écran ; rien ne change si l'action n'y est plus.
    func setDone(_ done: Bool, action text: String, at index: Int, of id: UUID) async throws
    /// Les notes n'ont pas pu être écrites : la raison et l'état que décide `NotesUpdate` ; les notes d'avant restent.
    func saveNotesFailure(_ reason: String, status: MeetingStatus, for id: UUID) async throws

    /// Tous les comptes rendus écrits pour cette réunion, un par recette, celui qu'on montre compris.
    func reports(of id: UUID) async throws -> [MeetingNotes]

    /// Les questions posées sur une réunion, la plus ancienne d'abord. À part de `MeetingRecord` : ni cherchées, ni
    /// relues avec la liste.
    func questions(of id: UUID) async throws -> [MeetingExchange]
    /// Ajoute une question et sa réponse, ou la remplace. Jamais une création de réunion (`notFound`).
    func saveQuestion(_ exchange: MeetingExchange, of id: UUID) async throws
}

public enum MeetingStoreError: Error, Equatable {
    case notFound(UUID)
}

/// Réunions en mémoire : tests et rendu des écrans.
public actor InMemoryMeetingStore: MeetingStore {
    private var records: [UUID: MeetingRecord]
    private var questions: [UUID: [MeetingExchange]] = [:]
    private var reports: [UUID: [MeetingNotes]] = [:]

    public init(_ records: [MeetingRecord] = []) {
        self.records = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        reports = self.records.compactMapValues { $0.notes.map { [$0] } }
    }

    public func list() -> [MeetingSummary] {
        Self.newestFirst(records.values)
    }

    public func load(_ id: UUID) -> MeetingRecord? {
        records[id]
    }

    public func save(_ record: MeetingRecord) {
        var saved = record
        saved.speakerNames = records[record.id]?.speakerNames ?? [:]
        saved.userNotes = records[record.id]?.userNotes ?? ""
        records[record.id] = saved
        if let notes = saved.notes { keep(notes, of: record.id) }
    }

    public func finishRecording(_ record: MeetingRecord) throws {
        guard var saved = records[record.id] else { throw MeetingStoreError.notFound(record.id) }
        saved.status = record.status
        saved.endedAt = record.endedAt
        saved.segments = record.segments
        saved.gaps = record.gaps
        records[record.id] = saved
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
        questions[id] = nil
        reports[id] = nil
    }

    public func deleteAll(_ ids: Set<UUID>) -> Int {
        let doomed = ids.filter { records[$0].map { $0.status != .recording } ?? false }
        doomed.forEach(delete)
        return doomed.count
    }

    public func markInterrupted(_ id: UUID) {
        guard records[id]?.status == .recording else { return }
        records[id]?.status = .interrupted
    }

    public func rename(_ id: UUID, to title: String) throws {
        try update(id) { $0.title = title }
    }

    public func nameSpeaker(_ speakerIndex: Int, of id: UUID, as name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try update(id) { $0.speakerNames[speakerIndex] = trimmed.isEmpty ? nil : trimmed }
    }

    public func saveUserNotes(_ text: String, for id: UUID) throws {
        try update(id) { $0.userNotes = text }
    }

    public func saveNotes(_ notes: MeetingNotes, for id: UUID) throws {
        try update(id) {
            $0.notes = notes
            $0.status = .notesReady
            $0.notesFailure = nil
        }
        keep(notes, of: id)
    }

    public func setDone(_ done: Bool, action text: String, at index: Int, of id: UUID) throws {
        guard let record = records[id] else { throw MeetingStoreError.notFound(id) }
        guard var notes = record.notes, notes.setDone(done, action: text, at: index) else { return }
        try update(id) { $0.notes = notes }
        keep(notes, of: id)
    }

    public func reports(of id: UUID) -> [MeetingNotes] {
        reports[id, default: []]
    }

    private func keep(_ notes: MeetingNotes, of id: UUID) {
        reports[id, default: []].removeAll { $0.recipe == notes.recipe }
        reports[id, default: []].append(notes)
    }

    public func saveNotesFailure(_ reason: String, status: MeetingStatus, for id: UUID) throws {
        try update(id) {
            $0.notesFailure = reason
            $0.status = status
        }
    }

    public func questions(of id: UUID) -> [MeetingExchange] {
        questions[id, default: []].sorted { $0.askedAt < $1.askedAt }
    }

    public func saveQuestion(_ exchange: MeetingExchange, of id: UUID) throws {
        guard records[id] != nil else { throw MeetingStoreError.notFound(id) }
        questions[id, default: []].removeAll { $0.id == exchange.id }
        questions[id, default: []].append(exchange)
    }

    private func update(_ id: UUID, _ change: (inout MeetingRecord) -> Void) throws {
        guard var record = records[id] else { throw MeetingStoreError.notFound(id) }
        change(&record)
        records[id] = record
    }

    private static func newestFirst(_ records: some Sequence<MeetingRecord>) -> [MeetingSummary] {
        records.sorted { $0.startedAt > $1.startedAt }.map(MeetingSummary.init)
    }
}

/// Règles de recherche communes aux stockages : ce qui est cherché, et comment on compare.
public enum MeetingSearch {
    /// Textes où chercher : titre, transcription, notes.
    public static func texts(of record: MeetingRecord) -> [String] {
        var texts = [record.title] + record.segments.map(\.text) + record.speakerNames.values.sorted()
        if let notes = record.notes {
            texts += [notes.title, notes.summary] + notes.decisions.map(\.text) + notes.actions.map(\.text)
                + notes.openQuestions.map(\.text) + notes.sections.flatMap { [$0.title] + $0.points.map(\.text) }
        }
        if !record.userNotes.isEmpty { texts.append(RichNotes.plainText(record.userNotes)) }
        return texts
    }

    /// Minuscules, sans accents, une seule apostrophe et une seule sorte d'espace, espaces autour retirées.
    public static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
