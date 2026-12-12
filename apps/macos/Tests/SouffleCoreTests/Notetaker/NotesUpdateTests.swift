import Foundation
import Testing
@testable import SouffleCore

/// Ce qu'une demande de notes change à la réunion : rien de ce que l'utilisateur a fait n'est défait.
@Suite("Notes update")
struct NotesUpdateTests {
    private let previous = MeetingNotes(title: "Ancien", summary: "Avant.", actions: [ActionItem(text: "Relire", done: true)])
    private let fresh = MeetingNotes(title: "Lancement", summary: "Après.", actions: [ActionItem(text: "Relire"), ActionItem(text: "Écrire")])

    private func meeting(title: String, status: MeetingStatus, notes: MeetingNotes? = nil) -> MeetingRecord {
        MeetingRecord(startedAt: Date(timeIntervalSince1970: 0), platform: .meet, title: title, status: status, notes: notes)
    }

    @Test func aFailedRegenerateKeepsTheNotesAndTheirStatus() {
        let record = meeting(title: "Point", status: .notesReady, notes: previous)
        #expect(NotesUpdate.after(.failed(reason: "Crédit Anthropic épuisé"), for: record)
                == .failure(reason: "Crédit Anthropic épuisé", status: .notesReady))
    }

    @Test func aMeetingWithoutNotesBecomesNotesFailed() {
        let record = meeting(title: "Appel Google Meet", status: .transcribed)
        #expect(NotesUpdate.after(.failed(reason: "Claude n’a pas écrit ces notes"), for: record)
                == .failure(reason: "Claude n’a pas écrit ces notes", status: .notesFailed))
    }

    @Test func aChosenTitleIsNeverReplaced() {
        let chosen = meeting(title: "Point produit", status: .notesReady, notes: previous)
        guard case .notes(let notes, let title) = NotesUpdate.after(.written(fresh), for: chosen) else {
            Issue.record("notes expected")
            return
        }
        #expect(title == nil)
        // Les cases cochées des actions inchangées restent cochées.
        #expect(notes.actions.map(\.done) == [true, false])
    }

    @Test func theRecordingTitleGivesWayToTheNotesTitle() {
        let recorded = meeting(title: MeetingRecord.defaultTitle(platform: .meet), status: .transcribed)
        #expect(NotesUpdate.after(.written(fresh), for: recorded) == .notes(fresh, title: "Lancement"))
        let untitled = MeetingNotes(title: "", summary: "Après.")
        #expect(NotesUpdate.after(.written(untitled), for: recorded) == .notes(untitled, title: nil))
    }
}
