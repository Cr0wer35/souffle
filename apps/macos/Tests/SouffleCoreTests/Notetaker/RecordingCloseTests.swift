import Foundation
import Testing
@testable import SouffleCore

/// « Réunion enregistrée » et les notes seulement quand la réunion est vraiment écrite ; une réunion supprimée
/// pendant l'enregistrement ne part jamais chez Anthropic.
@Suite("Recording close")
struct RecordingCloseTests {
    @Test func aWrittenMeetingIsSavedAndGetsItsNotes() {
        let close = RecordingClose(status: .transcribed, failureReason: nil, wantsNotes: true, write: .written)
        #expect(close == RecordingClose(end: .saved, requestsNotes: true))
    }

    @Test func aDeletedMeetingShowsNothingAndSendsNothing() {
        for status in [MeetingStatus.transcribed, .interrupted] {
            let close = RecordingClose(status: status, failureReason: "Micro perdu", wantsNotes: true, write: .meetingGone)
            #expect(close == RecordingClose(end: .deleted, requestsNotes: false))
        }
    }

    @Test func aFailedFinalWriteSaysSoAndSendsNothing() {
        let close = RecordingClose(status: .transcribed, failureReason: nil, wantsNotes: true, write: .failed)
        #expect(close == RecordingClose(end: .notSaved, requestsNotes: false))
    }

    @Test func anInterruptedMeetingGivesItsReason() {
        #expect(RecordingClose(status: .interrupted, failureReason: "Micro perdu", wantsNotes: false, write: .written).end
                == .stopped(reason: "Micro perdu"))
        #expect(RecordingClose(status: .interrupted, failureReason: nil, wantsNotes: false, write: .written).end
                == .stopped(reason: "Source perdue"))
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
        await #expect(throws: RefusingStore.Refused.self) {
            try await RecordingStart.begin(record, in: store) { captures += 1 }
        }
        #expect(captures == 0)
        #expect(try await store.list().isEmpty)
    }

    /// « Enregistrer », puis ⌘Q avant la fin de l'écriture.
    @Test func aMeetingNoLongerWantedOnceCreatedIsRemovedAndCapturesNothing() async throws {
        let store = InMemoryMeetingStore()
        var captures = 0
        try await RecordingStart.begin(record, in: store, isStillWanted: { false }) { captures += 1 }
        #expect(captures == 0)
        #expect(try await store.list().isEmpty)
    }

    @Test func aCreatedMeetingStartsItsCapture() async throws {
        let store = InMemoryMeetingStore()
        var captures = 0
        try await RecordingStart.begin(record, in: store) { captures += 1 }
        #expect(captures == 1)
        #expect(try await store.load(record.id)?.status == .recording)
    }
}
