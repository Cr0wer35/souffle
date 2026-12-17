import Foundation
import Testing
import SouffleCore
@testable import SouffleStorage

/// Les modifications ciblées : chacune change ce qu'elle dit, refait l'index des textes, et ne touche jamais à la
/// transcription.
@Suite("SQLiteMeetingStore updates")
struct SQLiteMeetingStoreUpdateTests {
    /// `database` est gardé par le test : son dossier disparaît avec lui.
    private func stored(_ record: MeetingRecord, in database: TemporaryDatabase) async throws -> SQLiteMeetingStore {
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        try await store.save(record)
        return store
    }

    @Test func renamingChangesTheTitleAndWhatSearchFinds() async throws {
        let record = Meetings.record("Réunion", text: "le budget")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.rename(record.id, to: "Point budget printemps")
        let loaded = try #require(try await store.load(record.id))
        #expect(loaded.title == "Point budget printemps")
        #expect(loaded.segments == record.segments)
        #expect(try await store.search("printemps").map(\.id) == [record.id])
        #expect(try await store.search("reunion").isEmpty)
    }

    /// Deux cases cochées coup sur coup : la seconde ne défait pas la première, et l'échec d'une réécriture reste dit.
    @Test func tickingAnActionChangesThatActionOnly() async throws {
        let notes = MeetingNotes(title: "N", summary: "S", actions: ["a", "b", "a"].map { ActionItem(text: $0) })
        let record = Meetings.record("Point", text: "bonjour", notes: notes)
        let database = try TemporaryDatabase()
        let memory = InMemoryMeetingStore([record])
        for store in [try await stored(record, in: database), memory] as [any MeetingStore] {
            try await store.saveNotesFailure("Hors ligne", status: .notesReady, for: record.id)
            try await store.setDone(true, action: "a", at: 2, of: record.id)
            try await store.setDone(true, action: "b", at: 1, of: record.id)
            let loaded = try #require(try await store.load(record.id))
            #expect(loaded.notes?.actions.map(\.done) == [false, true, true])
            #expect(loaded.notesFailure == "Hors ligne")
            #expect(try await store.reports(of: record.id).map(\.actions) == [loaded.notes?.actions])
            // Le compte rendu a changé entre-temps : l'action se retrouve par son texte, ou rien ne change.
            try await store.setDone(false, action: "b", at: 0, of: record.id)
            try await store.setDone(true, action: "partie", at: 0, of: record.id)
            #expect(try await store.load(record.id)?.notes?.actions.map(\.done) == [false, false, true])
        }
    }

    @Test func aNamedVoiceIsKeptAcrossSavesSearchedAndUnnamedByAnEmptyName() async throws {
        let record = Meetings.record("Point", text: "bonjour")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.nameSpeaker(0, of: record.id, as: "  Claire ")
        try await store.nameSpeaker(2, of: record.id, as: "Karim")
        #expect(try await store.load(record.id)?.speakerNames == [0: "Claire", 2: "Karim"])
        #expect(try await store.search("clai").map(\.id) == [record.id])
        // La sauvegarde finale d'un enregistrement ne porte pas de noms : ceux déjà donnés restent.
        try await store.save(record)
        #expect(try await store.load(record.id)?.speakerNames == [0: "Claire", 2: "Karim"])
        try await store.nameSpeaker(0, of: record.id, as: " ")
        #expect(try await SQLiteMeetingStore(fileURL: database.fileURL).load(record.id)?.speakerNames == [2: "Karim"])
        #expect(try await store.search("claire").isEmpty)
    }

    /// Ses notes ne s'écrivent que par `saveUserNotes` : aucune autre écriture, même l'écriture finale, ne les efface.
    @Test func userNotesSurviveEveryOtherWriteAndAreSearched() async throws {
        var record = Meetings.record("Point", status: .recording, text: "bonjour")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.saveUserNotes("- budget validé\n- voir Claire", for: record.id)
        #expect(try await store.search("budget").map(\.id) == [record.id])
        try await store.save(record)
        record.status = .transcribed
        try await store.finishRecording(record)
        try await store.saveNotes(MeetingNotes(title: "Point", summary: "Rien"), for: record.id)
        try await store.rename(record.id, to: "Autre")
        let loaded = try #require(try await SQLiteMeetingStore(fileURL: database.fileURL).load(record.id))
        #expect(loaded.userNotes == "- budget validé\n- voir Claire")
        #expect(loaded.segments == record.segments)
        #expect(try await store.search("budget").map(\.id) == [record.id])
        try await store.saveUserNotes("", for: record.id)
        #expect(try await store.load(record.id)?.userNotes == "")
        #expect(try await store.search("budget").isEmpty)
    }

    /// Revenir à un style déjà écrit ne coûte rien : chaque recette garde son compte rendu, coches comprises.
    @Test func everyRecipeKeepsItsReportAndOnlyTheShownOneIsSearched() async throws {
        let record = Meetings.record("Point", text: "bonjour")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        var standard = MeetingNotes(title: "", summary: "longuement", actions: [ActionItem(text: "Prévenir")])
        let short = MeetingNotes(title: "", summary: "vite", recipe: ReportRecipe(.short))
        let mine = MeetingNotes(title: "", summary: "", recipe: ReportRecipe(.custom, instructions: "Les risques"),
                                sections: [NoteSection(title: "Risques", points: ["orage"])])
        try await store.saveNotes(standard, for: record.id)
        standard.actions[0].done = true
        try await store.saveNotes(standard, for: record.id)
        try await store.saveNotes(short, for: record.id)
        try await store.saveNotes(mine, for: record.id)
        let reports = try await SQLiteMeetingStore(fileURL: database.fileURL).reports(of: record.id)
        #expect(reports.count == 3 && reports.contains(standard) && reports.contains(short) && reports.contains(mine))
        #expect(try await store.load(record.id)?.notes == mine)
        #expect(try await store.search("orage").map(\.id) == [record.id])
        #expect(try await store.search("longuement").isEmpty)
    }

    @Test func userNotesNeverRecreateADeletedMeeting() async throws {
        let record = Meetings.record("Point")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.delete(record.id)
        await #expect(throws: MeetingStoreError.notFound(record.id)) { try await store.saveUserNotes("x", for: record.id) }
        #expect(try await store.list().isEmpty)
    }

    /// Une question ne s'écrit que par `saveQuestion` : ni l'écriture finale, ni le compte rendu ne l'effacent.
    @Test func questionsAreKeptInOrderAcrossEveryOtherWrite() async throws {
        var record = Meetings.record("Point", status: .recording, text: "bonjour")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        let asked = Date(timeIntervalSince1970: 1_765_000_000)
        let first = MeetingExchange(askedAt: asked, question: "Qui\u{00A0}?", answer: "Claire.")
        var second = MeetingExchange(askedAt: asked.addingTimeInterval(60), question: "Quand\u{00A0}?", answer: "Jeu", isCut: true)
        try await store.saveQuestion(second, of: record.id)
        try await store.saveQuestion(first, of: record.id)
        try await store.save(record)
        record.status = .transcribed
        try await store.finishRecording(record)
        try await store.saveNotes(MeetingNotes(title: "Point", summary: "Rien"), for: record.id)
        #expect(try await SQLiteMeetingStore(fileURL: database.fileURL).questions(of: record.id) == [first, second])
        // Enregistrée de nouveau, une question est remplacée, pas doublée.
        (second.answer, second.isCut) = ("Jeudi.", false)
        try await store.saveQuestion(second, of: record.id)
        #expect(try await store.questions(of: record.id) == [first, second])
        #expect(try await store.questions(of: UUID()).isEmpty)
    }

    @Test func aQuestionNeverRecreatesADeletedMeeting() async throws {
        let record = Meetings.record("Point")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.delete(record.id)
        await #expect(throws: MeetingStoreError.notFound(record.id)) {
            try await store.saveQuestion(MeetingExchange(question: "Qui ?", answer: "Claire."), of: record.id)
        }
        #expect(try await store.questions(of: record.id).isEmpty)
    }

    @Test func unchangedUserNotesAreNotWrittenAgain() async throws {
        let record = Meetings.record("Point")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        try await store.saveUserNotes("idem", for: record.id)
        let reader = try SQLiteConnection(fileURL: database.fileURL)
        try reader.run("UPDATE meetings SET updated_at_ms = 7", [])
        try await store.saveUserNotes("idem", for: record.id)
        #expect(try reader.rows("SELECT updated_at_ms FROM meetings") { $0.int(0) } == [7])
    }

    @Test func notesSavedThenFailedKeepTheTranscriptAndThePreviousNotes() async throws {
        let record = Meetings.record("Point", status: .transcribed, text: "on lance lundi")
        let database = try TemporaryDatabase()
        let store = try await stored(record, in: database)
        let notes = MeetingNotes(title: "Lancement", summary: "On lance lundi.", decisions: ["Lancer lundi"])
        try await store.saveNotes(notes, for: record.id)
        var loaded = try #require(try await store.load(record.id))
        #expect(loaded.notes == notes)
        #expect(loaded.status == .notesReady)
        #expect(loaded.segments == record.segments)
        #expect(try await store.search("lancement").map(\.id) == [record.id])
        try await store.saveNotesFailure("Crédit Anthropic épuisé", status: .notesReady, for: record.id)
        loaded = try #require(try await SQLiteMeetingStore(fileURL: database.fileURL).load(record.id))
        #expect(loaded.status == .notesReady)
        #expect(loaded.notesFailure == "Crédit Anthropic épuisé")
        #expect(loaded.notes == notes)
        #expect(loaded.segments == record.segments)
        // Des notes écrites effacent l'échec.
        try await store.saveNotes(notes, for: record.id)
        #expect(try await store.load(record.id)?.notesFailure == nil)
    }

    @Test func updatingAnUnknownMeetingThrowsAndWritesNothing() async throws {
        let database = try TemporaryDatabase()
        let store = try await stored(Meetings.record("Gardée"), in: database)
        let unknown = UUID()
        await #expect(throws: MeetingStoreError.notFound(unknown)) { try await store.rename(unknown, to: "x") }
        await #expect(throws: MeetingStoreError.notFound(unknown)) { try await store.nameSpeaker(0, of: unknown, as: "x") }
        await #expect(throws: MeetingStoreError.notFound(unknown)) {
            try await store.saveNotes(MeetingNotes(title: "", summary: "x"), for: unknown)
        }
        await #expect(throws: MeetingStoreError.notFound(unknown)) {
            try await store.saveNotesFailure("x", status: .notesFailed, for: unknown)
        }
        let names = try SQLiteConnection(fileURL: database.fileURL).rows("SELECT count(*) FROM speaker_names") { $0.int(0) }
        #expect(names == [0])
    }

    /// Un titre changé pendant l'enregistrement survit à l'écriture finale ; la transcription, elle, est complétée.
    @Test func finishingARecordingKeepsATitleRenamedMeanwhile() async throws {
        let database = try TemporaryDatabase()
        let store = try SQLiteMeetingStore(fileURL: database.fileURL)
        let recording = MeetingRecord(startedAt: Date(timeIntervalSince1970: 1_765_000_000), platform: .meet,
                                      title: MeetingRecord.defaultTitle(platform: .meet), status: .recording)
        try await store.save(recording)
        try await store.rename(recording.id, to: "Point budget")

        var final = recording
        final.status = .transcribed
        final.endedAt = Date(timeIntervalSince1970: 1_765_000_600)
        final.segments = [TranscriptSegment(source: .microphone, startMs: 0, endMs: 900, text: "On valide le budget")]
        try await store.finishRecording(final)

        let saved = try #require(try await store.load(recording.id))
        #expect(saved.title == "Point budget")
        #expect(saved.status == .transcribed)
        #expect(saved.endedAt == final.endedAt)
        #expect(saved.segments == final.segments)
        #expect(try await store.search("point budget").map(\.id) == [recording.id])
        #expect(try await store.search("valide").map(\.id) == [recording.id])
    }
}
