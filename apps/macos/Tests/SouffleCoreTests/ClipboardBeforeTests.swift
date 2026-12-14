import Testing
@testable import SouffleCore

@Suite("ClipboardBefore")
struct ClipboardBeforeTests {
    @Test("A second paste before the clipboard came back keeps what the person had, not the first pasted text")
    func twoPastesInARow() {
        var before = ClipboardBefore<String>()
        let first = before.contents(at: 4) { "mine" }
        before.wrote(over: first, changeCount: 5)
        #expect(before.contents(at: 5) { "pasted by Souffle" } == "mine")
    }

    @Test("Something copied meanwhile is what must come back")
    func copiedMeanwhile() {
        var before = ClipboardBefore<String>()
        before.wrote(over: "mine", changeCount: 5)
        #expect(before.contents(at: 6) { "just copied" } == "just copied")
        before.forget()
        #expect(before.contents(at: 5) { "now" } == "now")
    }
}
