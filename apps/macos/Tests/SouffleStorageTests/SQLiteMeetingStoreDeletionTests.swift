import Foundation
import Testing
import SouffleCore
@testable import SouffleStorage

/// Supprimer une réunion ne doit rien laisser de lisible : ni ligne, ni index, ni octet dans la base ou son journal.
/// Marqueurs en minuscules ASCII, chacun d'une initiale que rien d'autre n'utilise : l'index plein texte les garde
/// entiers (il compresse les mots par préfixe commun), donc leurs octets se cherchent tels quels.
@Suite("SQLiteMeetingStore deletion")
struct SQLiteMeetingStoreDeletionTests {
    private static let markers = ["zxtitlemark", "qxsegmentmark", "wxnotesmark", "vxnamemark"]

    private static func secret(hoursAgo: Double = 1, status: MeetingStatus = .transcribed) -> MeetingRecord {
        Meetings.record("Projet zxtitlemark", hoursAgo: hoursAgo, status: status,
                        notes: MeetingNotes(title: "Notes", summary: "Décision wxnotesmark"))
    }

    /// Assez long pour déborder sur plusieurs pages : celles-ci, libérées, doivent aussi être recouvertes.
    private static let secretSegment = TranscriptSegment(source: .system, speakerIndex: 0, startMs: 0, endMs: 2_000,
                                                         text: String(repeating: "bla ", count: 3_000) + "qxsegmentmark")

    private func count(_ sql: String, in database: TemporaryDatabase) throws -> Int {
        try SQLiteConnection(fileURL: database.fileURL).rows(sql) { $0.int(0) }.first ?? 0
    }

    @Test func deletingAMeetingLeavesNoContentAfterAReopen() async throws {
        let database = try TemporaryDatabase()
        let secret = Self.secret(status: .recording)
        let kept = [Meetings.record("Équipe", hoursAgo: 2, text: "Le budget de l’été"), Meetings.record("Client", hoursAgo: 3)]
        do {
            let store = try SQLiteMeetingStore(fileURL: database.fileURL)
            for record in [secret] + kept { try await store.save(record) }
            #expect(try await store.search("ete").map(\.id) == [kept[0].id])
            #expect(try await store.search("été").map(\.id) == [kept[0].id])
            try await store.append([Self.secretSegment], gaps: [], to: secret.id)
            try await store.nameSpeaker(0, of: secret.id, as: "vxnamemark")
        }
        do {
            let store = try SQLiteMeetingStore(fileURL: database.fileURL)
            #expect(try await store.markInterruptedRecordings() == 1)
            #expect(try await store.load(secret.id)?.segments == [Self.secretSegment])
            for marker in Self.markers { #expect(try database.contains(marker), "\(marker) written before the delete") }
            try await store.delete(secret.id)
            // Connexion encore ouverte, comme dans l'app : la base et son journal sont déjà propres.
            for marker in Self.markers { #expect(try database.contains(marker) == false, "\(marker) readable before closing") }
        }
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        #expect(try await store.load(secret.id) == nil)
        #expect(try await store.list().map(\.id) == kept.map(\.id))
        for marker in Self.markers {
            #expect(try await store.search(marker).isEmpty)
            #expect(try database.contains(marker) == false, "\(marker) still readable on disk")
        }
        #expect(try count("SELECT count(*) FROM segments WHERE meeting_id = '\(secret.id.uuidString.lowercased())'", in: database) == 0)
        #expect(try count("SELECT count(*) FROM segments_fts WHERE segments_fts MATCH 'qxsegmentmark'", in: database) == 0)
        #expect(try count("SELECT count(*) FROM notes_fts WHERE notes_fts MATCH 'zxtitlemark OR wxnotesmark OR vxnamemark'", in: database) == 0)
        #expect(try count("SELECT count(*) FROM speaker_names", in: database) == 0)
        #expect(try count("SELECT count(*) FROM deleted_meetings", in: database) == 1)
        #expect(try await store.search("ete").map(\.id) == [kept[0].id])
    }

    @Test func deletingEverythingLeavesNoContentAndOneTombstonePerMeeting() async throws {
        let database = try TemporaryDatabase()
        do {
            let store = try SQLiteMeetingStore(fileURL: database.fileURL)
            let secret = Self.secret()
            try await store.save(secret)
            try await store.append([Self.secretSegment], gaps: [TranscriptGap(source: .system, startMs: 0, endMs: 10)], to: secret.id)
            try await store.nameSpeaker(0, of: secret.id, as: "vxnamemark")
            try await store.save(Meetings.record("Autre", hoursAgo: 2, text: "autre chose"))
            for marker in Self.markers { #expect(try database.contains(marker), "\(marker) written before the delete") }
            try await store.deleteAll()
            for marker in Self.markers { #expect(try database.contains(marker) == false, "\(marker) readable before closing") }
        }
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        #expect(try await store.list().isEmpty)
        for marker in Self.markers + ["autre chose"] {
            #expect(try database.contains(marker) == false, "\(marker) still readable on disk")
        }
        for table in ["segments", "gaps", "segments_fts", "notes_fts", "speaker_names", "meetings"] {
            #expect(try count("SELECT count(*) FROM \(table)", in: database) == 0)
        }
        #expect(try count("SELECT count(*) FROM deleted_meetings", in: database) == 2)
    }

    /// La purge de conservation, Notetaker éteint compris : sur le fichier, comme l'app l'ouvre, elle efface tout le
    /// contenu des réunions expirées, garde les autres et dit combien il en reste.
    @Test func theRetentionPurgeLeavesNoContentOfExpiredMeetings() async throws {
        let database = try TemporaryDatabase()
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let kept = Meetings.record("Récente", hoursAgo: 24 * 10, text: "toujours là")
        do {
            let store = try SQLiteMeetingStore(fileURL: database.fileURL)
            let secret = Self.secret(hoursAgo: 24 * 40)
            try await store.save(secret)
            try await store.append([Self.secretSegment], gaps: [], to: secret.id)
            try await store.nameSpeaker(0, of: secret.id, as: "vxnamemark")
            try await store.save(kept)
            try await store.save(Meetings.record("En cours", hoursAgo: 24 * 50, status: .recording))
        }
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        #expect(try await RetentionPolicy(days: 30).purge(store, now: now) == PurgeResult(deleted: 1, remaining: 2))
        #expect(Set(try await store.list().map(\.title)) == ["Récente", "En cours"])
        for marker in Self.markers { #expect(try database.contains(marker) == false, "\(marker) still readable on disk") }
        #expect(try await store.search("toujours").map(\.id) == [kept.id])
        #expect(try count("SELECT count(*) FROM deleted_meetings", in: database) == 1)
    }

    /// Supprimée par sa corbeille pendant l'enregistrement : l'écriture finale de l'enregistreur ne recrée rien, ni
    /// ligne, ni segment, ni index. (« Supprimer toutes les réunions », lui, épargne une réunion en cours.)
    @Test func finishingADeletedRecordingRecreatesNothing() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        var recording = Self.secret(status: .recording)
        recording.notes = nil
        try await store.save(recording)
        try await store.append([Self.secretSegment], gaps: [], to: recording.id)
        try await store.delete(recording.id)

        var final = recording
        final.status = .transcribed
        final.segments = [Self.secretSegment]
        await #expect(throws: MeetingStoreError.notFound(recording.id)) { try await store.finishRecording(final) }
        #expect(try await store.list().isEmpty)
        for table in ["meetings", "segments", "gaps", "segments_fts", "notes_fts"] {
            #expect(try count("SELECT count(*) FROM \(table)", in: database) == 0, "\(table) after finishing")
        }
        for marker in ["zxtitlemark", "qxsegmentmark"] {
            #expect(try database.contains(marker) == false, "\(marker) readable after finishing")
        }
    }

    /// « Supprimer toutes les réunions » ne touche jamais une réunion qu'on enregistre, même si l'interface se trompe :
    /// elle survit entière, et le nombre supprimé est celui des autres.
    @Test func deletingEverythingSparesARecordingInProgress() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let finished = Self.secret()
        let recording = Meetings.record("En cours", hoursAgo: 0.5, status: .recording, text: "toujours là")
        try await store.save(finished)
        try await store.save(recording)
        try await store.append([TranscriptSegment(source: .microphone, startMs: 2_000, endMs: 3_000, text: "suite")],
                               gaps: [], to: recording.id)
        try await store.deleteAll()

        #expect(try await store.list().map(\.id) == [recording.id])
        #expect(try await store.load(recording.id)?.segments.count == 2)
        #expect(try await store.search("toujours").map(\.id) == [recording.id])
        for marker in ["zxtitlemark", "wxnotesmark"] { #expect(try database.contains(marker) == false, "\(marker) still readable") }
        #expect(try count("SELECT count(*) FROM deleted_meetings", in: database) == 1)
    }

    @Test func deletingAnUnknownMeetingRecordsNothing() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        try await store.save(Meetings.record("Gardée"))
        try await store.delete(UUID())
        #expect(try await store.list().count == 1)
        #expect(try count("SELECT count(*) FROM deleted_meetings", in: database) == 0)
    }
}
