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
