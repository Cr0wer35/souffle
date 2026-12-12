import Testing
@testable import SouffleCore

@Suite("RecorderMachine")
struct RecorderMachineTests {
    private func recording(at time: Double = 100, platform: CallPlatform? = .zoom) -> RecorderMachine {
        var machine = RecorderMachine(maximumDuration: 3_600)
        _ = machine.handle(.start(platform: platform, at: time))
        return machine
    }

    @Test func startCreatesTheMeetingAndShowsTheIndicator() {
        var machine = RecorderMachine()
        #expect(machine.handle(.start(platform: .meet, at: 10)) == [.startCapture(platform: .meet), .showIndicator(.recording)])
        #expect(machine.isRecording)
    }

    @Test func stopAndCallEndCloseTheMeetingThenAskForNotes() {
        let finished: [RecorderAction] = [.stopCapture, .closeMeeting(.transcribed), .hideIndicator, .requestNotes]
        var stopped = recording()
        #expect(stopped.handle(.stop(at: 200)) == finished)
        #expect(!stopped.isRecording)
        var ended = recording()
        #expect(ended.handle(.callEnded(at: 200)) == finished)
    }

    @Test func maximumDurationStopsTheRecording() {
        var machine = recording(at: 100)
        #expect(machine.handle(.tick(at: 3_699)).isEmpty)
        #expect(machine.handle(.tick(at: 3_700)) == [.stopCapture, .closeMeeting(.transcribed), .hideIndicator, .requestNotes])
    }

    @Test func indicatorShowsReconnectingUntilEverySourceIsBack() {
        var machine = recording()
        #expect(machine.handle(.connectionLost(.system)) == [.showIndicator(.reconnecting)])
        #expect(machine.handle(.connectionLost(.microphone)).isEmpty)
        #expect(machine.handle(.connectionRestored(.system)).isEmpty)
        #expect(machine.handle(.connectionRestored(.microphone)) == [.showIndicator(.recording)])
        #expect(machine.handle(.connectionRestored(.microphone)).isEmpty)
    }

    @Test func aLostSourceEndsTheMeetingAsInterruptedWithoutNotes() {
        var machine = recording()
        #expect(machine.handle(.sourceFailed(.microphone)) == [.stopCapture, .closeMeeting(.interrupted), .hideIndicator])
        #expect(!machine.isRecording)
    }

    @Test func eventsOutOfPlaceDoNothing() {
        var idle = RecorderMachine()
        #expect(idle.handle(.stop(at: 1)).isEmpty)
        #expect(idle.handle(.callEnded(at: 1)).isEmpty)
        #expect(idle.handle(.sourceFailed(.system)).isEmpty)
        var busy = recording()
        #expect(busy.handle(.start(platform: .teams, at: 150)).isEmpty)
        #expect(busy.handle(.resume(at: 150)).isEmpty)
        #expect(idle.handle(.pause(at: 1)).isEmpty)
    }

    // MARK: - Pause

    private func paused(at time: Double = 160) -> RecorderMachine {
        var machine = recording(at: 100)
        _ = machine.handle(.pause(at: time))
        return machine
    }

    @Test func pauseStopsTheCapturesButKeepsTheMeetingOpen() {
        var machine = recording(at: 100)
        #expect(machine.handle(.pause(at: 160)) == [.pauseCapture, .showIndicator(.paused)])
        #expect(machine.isRecording)
        #expect(machine.recordedSeconds(at: 500) == 60)
    }

    @Test func resumeMarksThePauseAndRestartsTheCaptures() {
        var machine = paused(at: 160)
        #expect(machine.handle(.resume(at: 280)) == [.markPause(from: 160, to: 280), .resumeCapture, .showIndicator(.recording)])
        #expect(machine.recordedSeconds(at: 300) == 80)
    }

    @Test func stopOrCallEndWhilePausedMarksThePauseThenFinishes() {
        let finished: [RecorderAction] = [.markPause(from: 160, to: 200), .stopCapture, .closeMeeting(.transcribed),
                                          .hideIndicator, .requestNotes]
        var stopped = paused(at: 160)
        #expect(stopped.handle(.stop(at: 200)) == finished)
        #expect(!stopped.isRecording)
        var ended = paused(at: 160)
        #expect(ended.handle(.callEnded(at: 200)) == finished)
    }

    @Test func maximumDurationCountsRecordedTimeOnly() {
        var machine = RecorderMachine(maximumDuration: 3_600)
        _ = machine.handle(.start(platform: nil, at: 0))
        _ = machine.handle(.pause(at: 1_000))
        #expect(machine.handle(.tick(at: 10_000)).isEmpty)
        _ = machine.handle(.resume(at: 10_000))
        #expect(machine.handle(.tick(at: 12_599)).isEmpty)
        #expect(machine.handle(.tick(at: 12_600)) == [.stopCapture, .closeMeeting(.transcribed), .hideIndicator, .requestNotes])
    }

    @Test func eventsWhilePausedAreIgnored() {
        var machine = paused()
        #expect(machine.handle(.pause(at: 170)).isEmpty)
        #expect(machine.handle(.start(platform: .zoom, at: 170)).isEmpty)
        #expect(machine.handle(.connectionLost(.system)).isEmpty)
        #expect(machine.handle(.connectionRestored(.system)).isEmpty)
        #expect(machine.handle(.sourceFailed(.microphone)).isEmpty)
        #expect(machine.isRecording)
    }

    @Test func aReconnectionPendingAtPauseIsForgottenOnResume() {
        var machine = recording(at: 100)
        _ = machine.handle(.connectionLost(.system))
        _ = machine.handle(.pause(at: 160))
        #expect(machine.handle(.resume(at: 200)) == [.markPause(from: 160, to: 200), .resumeCapture, .showIndicator(.recording)])
        #expect(machine.handle(.connectionRestored(.system)).isEmpty)
    }
}
