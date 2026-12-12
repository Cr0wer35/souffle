import Foundation
import Testing
@testable import SouffleCore

/// « Réunion enregistrée » et les notes seulement quand la réunion est vraiment écrite ; une réunion supprimée
/// pendant l'enregistrement ne part jamais chez Anthropic.
@Suite("Recording close")
struct RecordingCloseTests {
    @Test func aWrittenMeetingIsSavedAndGetsItsNotes() {
        let close = RecordingClose(status: .transcribed, failureReason: nil, wantsNotes: true, created: true, write: .written)
        #expect(close == RecordingClose(end: .saved, requestsNotes: true))
    }

    @Test func aDeletedMeetingShowsNothingAndSendsNothing() {
        for status in [MeetingStatus.transcribed, .interrupted] {
            let close = RecordingClose(status: status, failureReason: "Micro perdu", wantsNotes: true, created: true, write: .meetingGone)
            #expect(close == RecordingClose(end: .deleted, requestsNotes: false))
        }
    }

    @Test func aFailedFinalWriteSaysSoAndSendsNothing() {
        let close = RecordingClose(status: .transcribed, failureReason: nil, wantsNotes: true, created: true, write: .failed)
        #expect(close == RecordingClose(end: .notSaved, requestsNotes: false))
    }

    @Test func anInterruptedMeetingGivesItsReason() {
        #expect(RecordingClose(status: .interrupted, failureReason: "Micro perdu", wantsNotes: false, created: true, write: .written).end
                == .stopped(reason: "Micro perdu"))
        #expect(RecordingClose(status: .interrupted, failureReason: nil, wantsNotes: false, created: true, write: .written).end
                == .stopped(reason: "Source perdue"))
    }

    /// Une création ratée n'est jamais prise pour une suppression : la fermeture dit que rien n'a été enregistré.
    @Test func aFailedCreationIsNeverTakenForADeletion() {
        let close = RecordingClose(status: .transcribed, failureReason: nil, wantsNotes: true, created: false, write: .meetingGone)
        #expect(close == RecordingClose(end: .notSaved, requestsNotes: false))
    }
}

/// La réunion est créée sur disque avant toute capture : si la création échoue, aucune session ne démarre et rien ne
/// part chez ElevenLabs.
@Suite("Recording start")
@MainActor
struct RecordingStartTests {
    private let record = MeetingRecord(startedAt: Date(timeIntervalSince1970: 1_800_000_000), title: "Appel", status: .recording)

    @Test func aRefusedCreationStartsNoSession() async throws {
        var captures = 0
        let store = RefusingStore(refusingSave: true)
        #expect(await RecordingStart.begin(record, in: store) { captures += 1 } == false)
        #expect(captures == 0)
        #expect(try await store.list().isEmpty)
    }

    @Test func aCreatedMeetingStartsItsCapture() async throws {
        let store = InMemoryMeetingStore()
        var captures = 0
        #expect(await RecordingStart.begin(record, in: store) { captures += 1 } == true)
        #expect(captures == 1)
        #expect(try await store.load(record.id)?.status == .recording)
    }
}
