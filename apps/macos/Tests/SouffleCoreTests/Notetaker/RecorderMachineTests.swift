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
    }
}
