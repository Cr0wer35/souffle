import SouffleCore
import Testing

@Suite("RecordingTabForm")
struct RecordingTabFormTests {
    private func form(_ moment: RecordingTabForm.Moment, _ size: RecordingTabSize, hovered: Bool = false,
                      announcing: Bool = false, window: Bool = false) -> RecordingTabForm {
        .make(moment, size: size, isHovered: hovered, isAnnouncing: announcing, isWindowOpen: window)
    }

    @Test("A meeting that is not recorded shows at every size, even behind the call window", arguments: RecordingTabSize.allCases)
    func troubleIsNeverHidden(size: RecordingTabSize) {
        #expect(form(.trouble, size) == .open(controls: false))
        #expect(form(.trouble, size, window: true) == .open(controls: false))
        #expect(form(.reconnecting, size, announcing: true) == .open(controls: false))
    }

    @Test("Small: large at first, then a pill that opens under the pointer")
    func small() {
        #expect(form(.recording, .small, announcing: true) == .open(controls: false))
        #expect(form(.recording, .small) == .pill)
        #expect(form(.recording, .small, hovered: true) == .open(controls: true))
        #expect(form(.reconnecting, .small) == .pill)
        #expect(form(.paused, .small) == .pill)
        #expect(form(.ending, .small) == .open(controls: false))
    }

    @Test("Large stays open, and offers to resume during a pause")
    func large() {
        #expect(form(.recording, .large) == .open(controls: false))
        #expect(form(.paused, .large) == .open(controls: true))
    }

    @Test("A question always shows", arguments: RecordingTabSize.allCases)
    func question(size: RecordingTabSize) {
        #expect(form(.asking, size) == .open(controls: true))
        #expect(form(.asking, size, window: true) == .open(controls: true))
    }

    @Test("Hidden, or behind the call window: nothing on the call", arguments: [RecordingTabForm.Moment.recording, .paused, .ending])
    func outOfTheWay(moment: RecordingTabForm.Moment) {
        #expect(form(moment, .hidden, hovered: true, announcing: true) == .none)
        #expect(form(moment, .small, window: true) == .none)
        #expect(form(moment, .large, window: true) == .none)
    }
}
